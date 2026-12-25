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
            if let old=cached(row),let hash=old.digest,let bytes=old.verifiedBytes{groups[hash,default:[]].append(candidate(row,bytes:bytes,sync:sync,albumMembership:true));continue}
            guard let asset=library.asset(row.id)else{unreadable+=1;continue}
            let resources=PHAssetResource.assetResources(for:asset).filter{
                [.photo,.video,.alternatePhoto,.pairedVideo,.fullSizePhoto,.fullSizeVideo].contains($0.type)
            }
            guard !resources.isEmpty else{unreadable+=1;continue}
            do{
                var pieces=[String]();var size:Int64=0
                for resource in resources {
                    let result=try await library.exactDigest(resource:resource)
                    let (sum,overflow)=size.addingReportingOverflow(result.bytes);if overflow{throw PhotoLibraryError.operationFailed};size=sum
                    pieces.append("\(resource.type.rawValue):\(result.digest):\(result.bytes)")
                }
                let digest=SHA256.hash(data:Data(pieces.sorted().joined(separator:"\n").utf8)).map{String(format:"%02x",$0)}.joined()
                save(row,digest:digest,bytes:size)
                groups[digest,default:[]].append(candidate(row,bytes:size,sync:sync,albumMembership:true))
            }catch{unreadable+=1;continue}
        }
        await progress(candidates.count,candidates.count)
        return (groups.filter{$0.value.count>1}.map{DuplicateGroup(digest:$0.key,items:$0.value)}.sorted{$0.digest<$1.digest},unreadable)
    }
    func series(_ rows:[AssetRow],sync:Bool,progress:@MainActor (Int,Int)->Void) async -> ([[Candidate]],Int){
        var unreadable=0
        let candidates=rows.map{candidate($0,sync:sync)}.filter{($0.kind == .photo || $0.kind == .screenshot) && $0.created != nil}
            .sorted{($0.created ?? 0)<($1.created ?? 0)}
        let eligible=candidates.enumerated().filter{index,item in
            let previous=index>0 ? candidates[index-1].created:nil
            let next=index+1<candidates.count ? candidates[index+1].created:nil
            guard let date=item.created else{return false}
            return (previous.map{date-$0<=15_000} ?? false) || (next.map{$0-date<=15_000} ?? false)
        }.map(\.element)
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
        await withCheckedContinuation{continuation in
            let options=PHImageRequestOptions();options.isNetworkAccessAllowed=false;options.deliveryMode = .highQualityFormat
            library.imageManager.requestImage(for:asset,targetSize:CGSize(width:32,height:32),contentMode:.aspectFit,options:options){image,info in
                if info?[PHImageResultIsDegradedKey] as? Bool == true{return}
                continuation.resume(returning:image)
            }
        }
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
