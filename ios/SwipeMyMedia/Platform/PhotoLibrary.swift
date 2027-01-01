import Foundation
import Photos
import AVFoundation
import CryptoKit
import UIKit

enum PhotoLibraryError: Error { case accessDenied, unavailable, operationFailed, cancelled, nonWritableAlbum }
struct NativeAlbum: Identifiable {
    let id: String
    let title: String
    let count: Int
    let coverID: String?
}
enum ResourceSizePolicy{
    static func selectedIndices(_ types:[PHAssetResourceType],video:Bool,live:Bool)->[Int]{
        func preferred(_ choices:[PHAssetResourceType])->Int?{
            for choice in choices{if let index=types.firstIndex(of:choice){return index}}
            return nil
        }
        if video{return [preferred([.fullSizeVideo,.video])].compactMap{$0}}
        guard let still=preferred([.fullSizePhoto,.photo,.alternatePhoto])else{return []}
        if live{
            guard let motion=preferred([.fullSizePairedVideo,.pairedVideo])else{return []}
            return [still,motion]
        }
        return [still]
    }
}
final class PhotoLibrary {
    let imageManager = PHCachingImageManager()
    static var authorization: PHAuthorizationStatus { PHPhotoLibrary.authorizationStatus(for: .readWrite) }
    static func requestAccess() async -> PHAuthorizationStatus {
        await PHPhotoLibrary.requestAuthorization(for: .readWrite)
    }
    private func accessible() -> Bool { Self.authorization == .authorized || Self.authorization == .limited }
    func visibleAssets() -> PHFetchResult<PHAsset> {
        let options=PHFetchOptions()
        options.includeHiddenAssets=false
        options.wantsIncrementalChangeDetails=true
        options.predicate=NSPredicate(format:"mediaType == %d OR mediaType == %d",
                                      PHAssetMediaType.image.rawValue,PHAssetMediaType.video.rawValue)
        return PHAsset.fetchAssets(with:options)
    }
    func row(_ item:PHAsset)->AssetRow{
        let name=PHAssetResource.assetResources(for:item).first?.originalFilename ?? ""
        let kind:MediaKind
        if item.mediaType == .video{
            if #available(iOS 26.0,*),item.mediaSubtypes.contains(.videoScreenRecording){kind = .screenRecording}
            else{let lower=name.lowercased();kind=(lower.hasPrefix("rpreplay")||lower.hasPrefix("screenrecord")) ? .screenRecording:.video}
        }else{kind=item.mediaSubtypes.contains(.photoScreenshot) ? .screenshot:.photo}
        let created=item.creationDate.map{Int64($0.timeIntervalSince1970*1000)}
        let revised=item.modificationDate.map{Int64($0.timeIntervalSince1970*1000)}
        var added:Int64?
        if #available(iOS 26.0,*){let date:Date?=item.addedDate;added=date.map{Int64($0.timeIntervalSince1970*1000)}}
        return AssetRow(id:item.localIdentifier,name:name,kind:kind.rawValue,created:created,added:added,bytes:nil,revised:revised,nativeFavorite:item.isFavorite,duration:item.mediaType == .video && item.duration.isFinite ? item.duration:nil)
    }
    func enumerate(_ result:PHFetchResult<PHAsset>,onBatch:([AssetRow],Int,Int)throws->Void)throws{
        guard accessible() else{throw PhotoLibraryError.accessDenied}
        var batch=[AssetRow]();batch.reserveCapacity(256)
        for offset in 0..<result.count{
            try Task.checkCancellation()
            batch.append(row(result.object(at:offset)))
            if batch.count==256{try onBatch(batch,offset+1,result.count);batch.removeAll(keepingCapacity:true)}
        }
        if !batch.isEmpty{try onBatch(batch,result.count,result.count)}
    }
    // Query only affected identifiers. Hidden assets and limited authorization are not proof of deletion.
    func changedRows(_ ids:Set<String>)throws->(visible:[AssetRow],hidden:Set<String>){
        guard accessible()else{throw PhotoLibraryError.accessDenied}
        let options=PHFetchOptions();options.includeHiddenAssets=true
        let all=Array(ids)
        var visible=[AssetRow](),hidden=Set<String>()
        for start in stride(from:0,to:all.count,by:500){
            try Task.checkCancellation()
            let end=min(start+500,all.count)
            let result=PHAsset.fetchAssets(withLocalIdentifiers:Array(all[start..<end]),options:options)
            for i in 0..<result.count{
                try Task.checkCancellation()
                let asset=result.object(at:i)
                if asset.isHidden{hidden.insert(asset.localIdentifier)}
                else if asset.mediaType == .image || asset.mediaType == .video{visible.append(row(asset))}
            }
        }
        return (visible,hidden)
    }
    func asset(_ id: String) -> PHAsset? {
        guard accessible() else { return nil }
        return PHAsset.fetchAssets(withLocalIdentifiers:[id],options:nil).firstObject
    }

    /// Revalidate the actual PhotoKit snapshot immediately before a confirmed
    /// local decision, rather than trusting an observer that may not have fired.
    func matchesVisibleRevisions(_ rows:[AssetRow],authorization:PHAuthorizationStatus)->Bool{
        if rows.isEmpty{return true}
        guard Self.authorization==authorization,accessible()else{return false}
        let expected=Dictionary(uniqueKeysWithValues:rows.map{($0.id,$0)})
        let ids=Array(expected.keys)
        let options=PHFetchOptions();options.includeHiddenAssets=false
        var seen=Set<String>()
        for start in stride(from:0,to:ids.count,by:500){
            guard !Task.isCancelled,Self.authorization==authorization else{return false}
            let assets=PHAsset.fetchAssets(withLocalIdentifiers:Array(ids[start..<min(start+500,ids.count)]),options:options)
            for i in 0..<assets.count{
                let asset=assets.object(at:i)
                guard let row=expected[asset.localIdentifier],!asset.isHidden,
                      asset.modificationDate.map({Int64($0.timeIntervalSince1970*1000)})==row.revised else{return false}
                seen.insert(asset.localIdentifier)
            }
        }
        return seen.count==expected.count && Self.authorization==authorization
    }

    func albums() -> [NativeAlbum] {
        guard accessible() else { return [] }
        let collections=PHAssetCollection.fetchAssetCollections(with:.album,subtype:.any,options:nil)
        var result=[NativeAlbum]()
        for index in 0..<collections.count {
            let album=collections.object(at:index)
            guard album.canPerform(.addContent) else { continue }
            let assets=PHAsset.fetchAssets(in:album,options:nil)
            result.append(NativeAlbum(id:album.localIdentifier,title:album.localizedTitle ?? "",count:assets.count,
                                      coverID:assets.lastObject?.localIdentifier))
        }
        return result
    }
    func createAlbum(_ title: String) async throws -> String {
        guard accessible() else { throw PhotoLibraryError.accessDenied }
        let trimmed=title.trimmingCharacters(in:.whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw PhotoLibraryError.operationFailed }
        var result: String?
        try await PHPhotoLibrary.shared().performChanges {
            result=PHAssetCollectionChangeRequest.creationRequestForAssetCollection(withTitle:trimmed).placeholderForCreatedAssetCollection.localIdentifier
        }
        guard let result else { throw PhotoLibraryError.operationFailed }
        return result
    }
    // Return only newly added memberships. Undo must not remove pre-existing album memberships.
    func add(_ id: String, to albumIDs: Set<String>) async throws -> Set<String> {
        guard !albumIDs.isEmpty, let item=asset(id) else { throw PhotoLibraryError.unavailable }
        let collection=PHAssetCollection.fetchAssetCollections(withLocalIdentifiers:Array(albumIDs),options:nil)
        guard collection.count == albumIDs.count else { throw PhotoLibraryError.nonWritableAlbum }
        var additions=[PHAssetCollection]()
        for index in 0..<collection.count {
            let album=collection.object(at:index)
            guard album.canPerform(.addContent) else { throw PhotoLibraryError.nonWritableAlbum }
            let existing=PHAsset.fetchAssets(in:album,options:nil)
            var found=false
            existing.enumerateObjects { asset, _, stop in
                if asset.localIdentifier == id { found=true; stop.pointee=true }
            }
            if !found { additions.append(album) }
        }
        if !additions.isEmpty {
            try await PHPhotoLibrary.shared().performChanges {
                for album in additions { PHAssetCollectionChangeRequest(for:album)?.addAssets([item] as NSArray) }
            }
        }
        for album in additions{
            let assets=PHAsset.fetchAssets(in:album,options:nil)
            var found=false
            assets.enumerateObjects{asset,_,stop in if asset.localIdentifier==id{found=true;stop.pointee=true}}
            guard found else{throw PhotoLibraryError.operationFailed}
        }
        return Set(additions.map(\.localIdentifier))
    }
    func remove(_ id: String, from albumIDs: Set<String>) async throws {
        guard !albumIDs.isEmpty else { return }
        guard let item=asset(id) else { throw PhotoLibraryError.unavailable }
        let albums=PHAssetCollection.fetchAssetCollections(withLocalIdentifiers:Array(albumIDs),options:nil)
        guard albums.count == albumIDs.count else { throw PhotoLibraryError.nonWritableAlbum }
        var writable=[PHAssetCollection]()
        for i in 0..<albums.count {
            let album=albums.object(at:i)
            guard album.canPerform(.removeContent) else { throw PhotoLibraryError.nonWritableAlbum }
            var found=false
            PHAsset.fetchAssets(in:album,options:nil).enumerateObjects{asset,_,stop in if asset.localIdentifier==id{found=true;stop.pointee=true}}
            guard found else{throw PhotoLibraryError.operationFailed}
            writable.append(album)
        }
        try await PHPhotoLibrary.shared().performChanges {
            for album in writable { PHAssetCollectionChangeRequest(for:album)?.removeAssets([item] as NSArray) }
        }
        for album in writable{
            var found=false
            PHAsset.fetchAssets(in:album,options:nil).enumerateObjects{asset,_,stop in if asset.localIdentifier==id{found=true;stop.pointee=true}}
            guard !found else{throw PhotoLibraryError.operationFailed}
        }
    }
    func setFavorite(_ id: String, value: Bool) async throws {
        guard let item=asset(id) else { throw PhotoLibraryError.unavailable }
        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest(for:item).isFavorite=value }
        guard asset(id)?.isFavorite == value else { throw PhotoLibraryError.operationFailed }
    }
    // PhotoKit's system deletion transaction transfers accessible user library assets to Recently Deleted.
    // The app never implements a permanent-delete or empty-trash operation.
    func sendToRecentlyDeleted(ids: Set<String>,targets:[AssetRow]) async throws {
        guard accessible(), !ids.isEmpty else { throw PhotoLibraryError.accessDenied }
        let expected=Dictionary(uniqueKeysWithValues:targets.map{($0.id,$0)})
        let assets=PHAsset.fetchAssets(withLocalIdentifiers:Array(ids),options:nil)
        guard assets.count==ids.count,Set(expected.keys)==ids else{throw PhotoLibraryError.unavailable}
        for index in 0..<assets.count{
            let asset=assets.object(at:index)
            guard !asset.isHidden,let row=expected[asset.localIdentifier],
                  asset.modificationDate.map({Int64($0.timeIntervalSince1970*1000)})==row.revised else{throw StateError.staleHistory}
        }
        try await PHPhotoLibrary.shared().performChanges { PHAssetChangeRequest.deleteAssets(assets) }
    }
    private var prefetched=[PHAsset]()
    /// Called by the viewer on handover, not during drag frames. Cache only two bounded, local previews.
    @MainActor func prefetch(_ ids:[String]){
        let target=CGSize(width:2000,height:2000)
        let options=PHImageRequestOptions();options.isNetworkAccessAllowed=false;options.deliveryMode = .opportunistic;options.resizeMode = .fast
        let next=ids.compactMap{asset($0)}
        let oldIDs=Set(prefetched.map(\.localIdentifier)),newIDs=Set(next.map(\.localIdentifier))
        imageManager.stopCachingImages(for:prefetched.filter{!newIDs.contains($0.localIdentifier)},targetSize:target,contentMode:.aspectFit,options:options)
        imageManager.startCachingImages(for:next.filter{!oldIDs.contains($0.localIdentifier)},targetSize:target,contentMode:.aspectFit,options:options)
        prefetched=next
    }
    func image(id: String, target: CGSize, network: Bool,
               progress: ((Double)->Void)? = nil,
               completion: @escaping (UIImage?,Bool,Error?)->Void) -> PHImageRequestID? {
        guard let item=asset(id) else { completion(nil,false,PhotoLibraryError.unavailable); return nil }
        let options=PHImageRequestOptions()
        options.isNetworkAccessAllowed=network
        options.deliveryMode = .opportunistic
        options.resizeMode = .fast
        options.progressHandler = { value,error,_,_ in
            DispatchQueue.main.async { progress?(value); if let error { completion(nil,false,error) } }
        }
        return imageManager.requestImage(for:item,targetSize:target,contentMode:.aspectFit,options:options) { image,info in
            if info?[PHImageCancelledKey] as? Bool == true{return}
            let degraded=info?[PHImageResultIsDegradedKey] as? Bool ?? false
            let error=info?[PHImageErrorKey] as? Error
            DispatchQueue.main.async { completion(image,degraded,error) }
        }
    }
    func videoPreview(id:String,completion:@escaping (UIImage?)->Void)->PHImageRequestID?{
        guard let item=asset(id),item.mediaType == .video,item.duration.isFinite else{return nil}
        let options=PHVideoRequestOptions();options.isNetworkAccessAllowed=false
        return imageManager.requestAVAsset(forVideo:item,options:options){asset,_,_ in
            guard let asset else{DispatchQueue.main.async{completion(nil)};return}
            Task{
                let generator=AVAssetImageGenerator(asset:asset)
                generator.appliesPreferredTrackTransform=true;generator.maximumSize=CGSize(width:320,height:320)
                let time=CMTime(seconds:max(0,item.duration/2),preferredTimescale:600)
                let result=try? await generator.image(at:time)
                let image=result.map{UIImage(cgImage:$0.image)}
                await MainActor.run{completion(image)}
            }
        }
    }
    func mediaResources(_ asset:PHAsset)->[PHAssetResource]{
        PHAssetResource.assetResources(for:asset).filter{[.photo,.video,.alternatePhoto,.pairedVideo,.fullSizePhoto,.fullSizeVideo,.fullSizePairedVideo].contains($0.type)}
    }
    // Current full-size representation plus the paired motion component for Live Photos.
    // Original/alternate representations, adjustment data and thumbnails are not additional payload.
    // This is the logical current asset size, not the Photos app's disk footprint.
    func sizeResources(_ asset:PHAsset)->[PHAssetResource]{
        sizeResources(PHAssetResource.assetResources(for:asset),video:asset.mediaType == .video,live:asset.mediaSubtypes.contains(.photoLive))
    }
    func sizeResources(_ resources:[PHAssetResource],video:Bool,live:Bool)->[PHAssetResource]{
        ResourceSizePolicy.selectedIndices(resources.map(\.type),video:video,live:live).map{resources[$0]}
    }
    func localSize(_ id:String,revision:Int64?) async throws -> Int64{
        guard let item=asset(id)else{throw PhotoLibraryError.unavailable}
        if item.modificationDate.map({Int64($0.timeIntervalSince1970*1000)}) != revision{throw StateError.staleHistory}
        let resources=sizeResources(item)
        guard !resources.isEmpty else{throw PhotoLibraryError.unavailable}
        var total:Int64=0
        for resource in resources{
            try Task.checkCancellation()
            let size=(try await readResource(resource,hash:false)).bytes
            let(sum,overflow)=total.addingReportingOverflow(size)
            guard !overflow else{throw PhotoLibraryError.operationFailed}
            total=sum
        }
        try Task.checkCancellation()
        guard let latest=asset(id),latest.modificationDate==item.modificationDate else{throw StateError.staleHistory}
        return total
    }
    // Resource handles are cancelled when a viewer or analysis task ends; never fetch cloud data for indexing.
    final class ResourceRead:@unchecked Sendable{
        typealias ResultValue=(digest:String,bytes:Int64)
        let lock=NSLock()
        var id:PHAssetResourceDataRequestID?
        var continuation:CheckedContinuation<ResultValue,Error>?
        var cancelled=false
        var finished=false
        var count:Int64=0
        var digest=SHA256()
        func start(_ next:CheckedContinuation<ResultValue,Error>)->Bool{
            lock.lock()
            if finished{lock.unlock();next.resume(throwing:CancellationError());return false}
            continuation=next;lock.unlock();return true
        }
        func install(_ request:PHAssetResourceDataRequestID){
            lock.lock();id=request;let stop=cancelled;lock.unlock()
            if stop{PHAssetResourceManager.default().cancelDataRequest(request)}
        }
        func receive(_ data:Data,hash:Bool){
            lock.lock();defer{lock.unlock()}
            guard !finished else{return}
            if hash{digest.update(data:data)}
            count+=Int64(data.count)
        }
        func complete(_ error:Error?,hash:Bool){
            lock.lock()
            guard !finished else{lock.unlock();return}
            finished=true
            let next=continuation;continuation=nil
            let value=(digest:hash ? digest.finalize().map{String(format:"%02x",$0)}.joined():"",bytes:count)
            lock.unlock()
            if let error{next?.resume(throwing:error)}else{next?.resume(returning:value)}
        }
        func cancel(){
            lock.lock();cancelled=true;let request=id
            let next=continuation;continuation=nil;finished=true;lock.unlock()
            next?.resume(throwing:CancellationError())
            if let request{PHAssetResourceManager.default().cancelDataRequest(request)}
        }
    }
    private func readResource(_ resource:PHAssetResource,hash:Bool)async throws->(digest:String,bytes:Int64){
        let state=ResourceRead()
        return try await withTaskCancellationHandler(operation:{
            try Task.checkCancellation()
            return try await withCheckedThrowingContinuation{continuation in
                guard state.start(continuation)else{return}
                let options=PHAssetResourceRequestOptions();options.isNetworkAccessAllowed=false
                let request=PHAssetResourceManager.default().requestData(for:resource,options:options,dataReceivedHandler:{data in
                    state.receive(data,hash:hash)
                },completionHandler:{error in state.complete(error,hash:hash)})
                state.install(request)
            }
        },onCancel:{state.cancel()})
    }
    func exactDigest(resource:PHAssetResource)async throws->(digest:String,bytes:Int64){try await readResource(resource,hash:true)}
}
