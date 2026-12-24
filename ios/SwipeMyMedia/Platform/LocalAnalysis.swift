import Foundation
import UIKit
import Photos
import CryptoKit
struct LocalAnalysis {
    let library:PhotoLibrary
    private func candidate(_ row:AssetRow,bytes:Int64?=nil)->Candidate{
        Candidate(id:row.id,bytes:bytes ?? row.bytes,kind:MediaKind(rawValue:row.kind) ?? .photo,
                  created:row.created,added:row.added,favorite:row.nativeFavorite,albumMemberships:0)
    }
    func duplicates(_ rows:[AssetRow],progress:@escaping (Int,Int)->Void) async -> [DuplicateGroup]{
        var groups=[String:[Candidate]]()
        var cache=[String:(String,Int64)]()
        let known=Dictionary(grouping:rows.filter{$0.bytes != nil}){"\($0.bytes!)"}
        let candidates=rows.filter{row in row.bytes==nil || (known["\(row.bytes!)"]?.count ?? 0)>1}
        for (index,row) in candidates.enumerated(){
            if Task.isCancelled{return []}
            defer{progress(index+1,candidates.count)}
            guard let asset=library.asset(row.id)else{continue}
            let resources=PHAssetResource.assetResources(for:asset).filter{
                [.photo,.video,.alternatePhoto,.pairedVideo,.fullSizePhoto,.fullSizeVideo].contains($0.type)
            }
            guard !resources.isEmpty else{continue}
            do{
                var pieces=[String]();var size:Int64=0
                for resource in resources {
                    let result=try await library.exactDigest(resource:resource)
                    size+=result.bytes
                    pieces.append("\(resource.type.rawValue):\(result.digest):\(result.bytes)")
                }
                let digest=SHA256.hash(data:Data(pieces.sorted().joined(separator:"\n").utf8)).map{String(format:"%02x",$0)}.joined()
                cache[row.id]=(digest,size)
                groups[digest,default:[]].append(candidate(row,bytes:size))
            }catch{continue}
        }
        return groups.filter{$0.value.count>1}.map{DuplicateGroup(digest:$0.key,items:$0.value)}
    }
    func series(_ rows:[AssetRow],progress:@escaping(Int,Int)->Void) async -> [[Candidate]]{
        let candidates=rows.map{candidate($0)}.filter{($0.kind == .photo || $0.kind == .screenshot) && $0.created != nil}
            .sorted{($0.created ?? 0)<($1.created ?? 0)}
        let eligible=candidates.enumerated().filter{index,item in
            let previous=index>0 ? candidates[index-1].created:nil
            let next=index+1<candidates.count ? candidates[index+1].created:nil
            guard let date=item.created else{return false}
            return (previous.map{date-$0<=15_000} ?? false) || (next.map{$0-date<=15_000} ?? false)
        }.map(\.element)
        var hashes=[String:UInt64]()
        for (index,item) in eligible.enumerated(){
            if Task.isCancelled{return []}
            if let asset=library.asset(item.id),let image=await thumbnail(asset),let hash=perceptual(image){hashes[item.id]=hash}
            progress(index+1,eligible.count)
        }
        return AnalysisRules.series(eligible,hashes:hashes)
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
