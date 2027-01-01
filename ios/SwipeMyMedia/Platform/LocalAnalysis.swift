import Foundation
import UIKit
import Photos
import CryptoKit
import GRDB
struct LocalAnalysis {
    let library:PhotoLibrary
    let database:LibraryDatabase?
    private struct Cached:Codable,FetchableRecord{let digest:String?;let verifiedBytes:Int64?;let perceptual:String?}
    private func cached(_ row:AssetRow)->Cached?{guard let revision=row.revised,let database else{return nil};return try? database.queue.read{db in try Cached.fetchOne(db,sql:"SELECT digest,verifiedBytes,perceptual FROM analysis_cache WHERE assetId=? AND revision=?",arguments:[row.id,revision])}}
    private func save(_ row:AssetRow,digest:String?=nil,bytes:Int64?=nil,perceptual:String?=nil){guard let revision=row.revised,let database else{return};let old=cached(row);try? database.queue.write{db in try db.execute(sql:"INSERT OR REPLACE INTO analysis_cache(assetId,revision,digest,verifiedBytes,perceptual) VALUES (?,?,?,?,?)",arguments:[row.id,revision,digest ?? old?.digest,bytes ?? old?.verifiedBytes,perceptual ?? old?.perceptual])}}
    private func candidate(_ row:AssetRow,bytes:Int64?=nil,sync:Bool,albumMembership:Bool=false)->Candidate{
        Candidate(id:row.id,bytes:bytes ?? row.bytes,kind:MediaKind(rawValue:row.kind) ?? .photo,
                  created:row.created,added:row.added,favorite:sync ? row.nativeFavorite:row.localFavorite,albumMemberships:albumMembership ? (library.asset(row.id).map{PHAssetCollection.fetchAssetCollectionsContaining($0,with:.album,options:nil).count} ?? 0):0)
    }
    func duplicates(_ rows:[AssetRow],sync:Bool,progress:@MainActor (Int,Int)->Void) async -> ([DuplicateGroup],Int){
        var unreadable=0
        var groups=[String:[Candidate]]()
        let known=Dictionary(grouping:rows.filter{$0.bytes != nil}){"\($0.bytes!)"}
        let candidates=rows.contains{$0.bytes==nil} ? rows:rows.filter{row in (known["\(row.bytes!)"]?.count ?? 0)>1}
        for (index,row) in candidates.enumerated(){
            if Task.isCancelled{return ([],unreadable)}
            await progress(index,candidates.count)
            if let old=cached(row),let hash=old.digest,let bytes=old.verifiedBytes{groups[hash,default:[]].append(candidate(row,bytes:bytes,sync:sync));continue}
            guard let asset=library.asset(row.id)else{unreadable+=1;continue}
            let resources=library.mediaResources(asset)
            guard !resources.isEmpty else{unreadable+=1;continue}
            do{
                var pieces=[String]();var sizes=[PHAssetResourceType:Int64]()
                for resource in resources {
                    let result=try await library.exactDigest(resource:resource)
                    if sizes[resource.type]==nil{sizes[resource.type]=result.bytes}
                    pieces.append("\(resource.type.rawValue):\(result.digest):\(result.bytes)")
                }
                let digest=SHA256.hash(data:Data(pieces.sorted().joined(separator:"\n").utf8)).map{String(format:"%02x",$0)}.joined()
                var size:Int64=0
                let sizeResources=library.sizeResources(resources,video:asset.mediaType == .video,live:asset.mediaSubtypes.contains(.photoLive))
                guard !sizeResources.isEmpty else{throw PhotoLibraryError.operationFailed}
                for resource in sizeResources{
                    guard let bytes=sizes[resource.type] else{throw PhotoLibraryError.operationFailed}
                    let (sum,overflow)=size.addingReportingOverflow(bytes);guard !overflow else{throw PhotoLibraryError.operationFailed};size=sum
                }
                save(row,digest:digest,bytes:size)
                groups[digest,default:[]].append(candidate(row,bytes:size,sync:sync))
            }catch{if Task.isCancelled{return ([],unreadable)};unreadable+=1;continue}
        }
        await progress(candidates.count,candidates.count)
        let knownRows=Dictionary(uniqueKeysWithValues:rows.map{($0.id,$0)})
        var duplicates=[DuplicateGroup]()
        for (digest,items) in groups where items.count>1{
            if Task.isCancelled{return ([],unreadable)}
            let enriched=items.compactMap{item in knownRows[item.id].map{candidate($0,bytes:item.bytes,sync:sync,albumMembership:true)}}
            duplicates.append(DuplicateGroup(digest:digest,items:enriched))
        }
        return (duplicates.sorted{$0.digest<$1.digest},unreadable)
    }
    func series(_ rows:[AssetRow],sync:Bool,progress:@MainActor (Int,Int)->Void) async -> ([[Candidate]],Int){
        var unreadable=0
        let all: [Candidate] = rows.map { row in
            candidate(row, sync: sync)
        }
        let eligible: [Candidate] = AnalysisRules.eligibleSeriesCandidates(all)
        var hashes=[String:UInt64]()
        let known=Dictionary(uniqueKeysWithValues:rows.map{($0.id,$0)})
        for (index,item) in eligible.enumerated(){
            if Task.isCancelled{return ([],unreadable)}
            if let row=known[item.id],let value=cached(row)?.perceptual,let hash=UInt64(value){hashes[item.id]=hash}
            else if let asset=library.asset(item.id),let image=await thumbnail(asset),let hash=perceptual(image){hashes[item.id]=hash;if let row=known[item.id]{save(row,perceptual:String(hash))}}
            if hashes[item.id]==nil{unreadable+=1}
            await progress(index+1,eligible.count)
        }
        return (AnalysisRules.series(eligible,hashes:hashes),unreadable)
    }
    private func thumbnail(_ asset:PHAsset) async -> UIImage?{
        let read=ThumbnailRead(manager:library.imageManager)
        return await withTaskCancellationHandler(operation:{
            await withCheckedContinuation{continuation in
                guard read.start(continuation) else{return}
                let options=PHImageRequestOptions();options.isNetworkAccessAllowed=false;options.deliveryMode = .highQualityFormat
                let id=library.imageManager.requestImage(for:asset,targetSize:CGSize(width:32,height:32),contentMode:.aspectFit,options:options){image,info in
                    if info?[PHImageCancelledKey] as? Bool == true || info?[PHImageErrorKey] != nil{read.finish(nil);return}
                    if info?[PHImageResultIsDegradedKey] as? Bool == true{return}
                    read.finish(image)
                }
                read.register(id)
            }
        },onCancel:{read.cancel()})
    }
    private func perceptual(_ image:UIImage)->UInt64?{
        guard let cg=image.cgImage else{return nil}
        var bytes=[UInt8](repeating:0,count:64)
        let success=bytes.withUnsafeMutableBytes{data->Bool in
            guard let context=CGContext(data:data.baseAddress,width:8,height:8,bitsPerComponent:8,bytesPerRow:8,space:CGColorSpaceCreateDeviceGray(),bitmapInfo:CGImageAlphaInfo.none.rawValue)else{return false}
            context.draw(cg,in:CGRect(x:0,y:0,width:8,height:8));return true
        }
        guard success else{return nil}
        let average=Double(bytes.map(Int.init).reduce(0,+))/64
        return bytes.enumerated().reduce(UInt64(0)){Double($1.element)>=average ? $0 | (1 << $1.offset):$0}
    }
}

// A callback can race task cancellation or arrive before requestImage returns its ID.
private final class ThumbnailRead:@unchecked Sendable{
    private let manager:PHImageManager
    private let lock=NSLock()
    private var continuation:CheckedContinuation<UIImage?,Never>?
    private var id:PHImageRequestID?
    private var finished=false
    private var cancelled=false
    init(manager:PHImageManager){self.manager=manager}
    func start(_ next:CheckedContinuation<UIImage?,Never>)->Bool{
        lock.lock()
        if finished{lock.unlock();next.resume(returning:nil);return false}
        continuation=next;lock.unlock();return true
    }
    func register(_ request:PHImageRequestID){
        lock.lock();id=request;let stop=cancelled;lock.unlock()
        if stop{manager.cancelImageRequest(request)}
    }
    func finish(_ image:UIImage?){
        lock.lock();guard !finished else{lock.unlock();return}
        finished=true;let next=continuation;continuation=nil;lock.unlock();next?.resume(returning:image)
    }
    func cancel(){
        lock.lock();cancelled=true;let request=id;lock.unlock()
        finish(nil);if let request{manager.cancelImageRequest(request)}
    }
}
