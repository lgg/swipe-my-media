import SwiftUI
import Photos
import UIKit

enum StoryRenderer{
    static func render(_ variant:Int,rows:[LifetimeRow])->UIImage{
        let emerald=UIColor(red:38/255,green:185/255,blue:106/255,alpha:1)
        let soft=UIColor(red:231/255,green:231/255,blue:231/255,alpha:1)
        let ink=UIColor(red:24/255,green:24/255,blue:27/255,alpha:1)
        let background=variant==1 ? emerald : variant==2 ? UIColor(white:250/255,alpha:1):.black
        let foreground=variant==0 ? soft:ink
        let format=UIGraphicsImageRendererFormat();format.scale=1;format.opaque=true
        return UIGraphicsImageRenderer(size:CGSize(width:1080,height:1920),format:format).image{context in
            background.setFill();context.fill(CGRect(x:0,y:0,width:1080,height:1920))
            UIImage(named:"Brand")?.draw(in:CGRect(x:464,y:104,width:152,height:152))
            func text(_ content:String,y:CGFloat,height:CGFloat,size:CGFloat,color:UIColor,bold:Bool=false){
                let style=NSMutableParagraphStyle();style.alignment = .center
                let attrs:[NSAttributedString.Key:Any]=[.font:UIFont.systemFont(ofSize:size,weight:bold ? .bold:.regular),.foregroundColor:color,.paragraphStyle:style]
                (content as NSString).draw(with:CGRect(x:90,y:y,width:900,height:height),options:[.usesLineFragmentOrigin,.usesFontLeading],attributes:attrs,context:nil)
            }
            text(L("app_name"),y:270,height:80,size:44,color:foreground,bold:true)
            text(L(variant==1 ? "story_emerald":variant==2 ? "story_white":"story_amoled"),y:400,height:310,size:74,color:foreground,bold:true)
            if variant==1{ink.setFill();UIBezierPath(roundedRect:CGRect(x:90,y:730,width:900,height:1070),cornerRadius:54).fill()}
            let statColor=variant==1 ? soft:foreground
            text(rows.filter(\.sorted).count.formatted(),y:826,height:180,size:140,color:variant==0 ? emerald:statColor,bold:true)
            text(L("sorted"),y:1030,height:78,size:44,color:statColor)
            text(byteText(rows.compactMap(\.trashBytes).reduce(0,+)),y:1150,height:150,size:116,color:statColor,bold:true)
            text(L("sent_to_trash"),y:1340,height:78,size:44,color:statColor)
            let photos=rows.filter{$0.trashed&&($0.kind==MediaKind.photo.rawValue||$0.kind==MediaKind.screenshot.rawValue)}.count
            let videos=rows.filter{$0.trashed&&($0.kind==MediaKind.video.rawValue||$0.kind==MediaKind.screenRecording.rawValue)}.count
            text(String(format:L("story_photos"),photos),y:1470,height:80,size:55,color:statColor)
            text(String(format:L("story_videos"),videos),y:1570,height:80,size:55,color:statColor)
        }
    }
}
struct ShareSheet:UIViewControllerRepresentable {
    let image:UIImage
    func makeUIViewController(context:Context)->UIActivityViewController{UIActivityViewController(activityItems:[image],applicationActivities:nil)}
    func updateUIViewController(_ controller:UIActivityViewController,context:Context){}
}
struct StoryView:View {
    @ObservedObject var model:AppModel
    @Environment(\.dismiss) var dismiss
    @State var variant=0
    @State var sharing=false
    @State var images:[UIImage]=[]
    var body:some View {
        VStack {
            HStack{IconButton(mark:.back,label:L("back")){dismiss()};Spacer()}
            if images.count==3{
                TabView(selection:$variant){ForEach(0..<3){index in Image(uiImage:images[index]).resizable().scaledToFit().tag(index)}}
                    .tabViewStyle(.page(indexDisplayMode:.automatic))
                HStack{
                    Button(L("share")){sharing=true}.buttonStyle(.borderedProminent)
                    Button(L("save")){Task{do{let image=images[variant];try await PHPhotoLibrary.shared().performChanges{PHAssetChangeRequest.creationRequestForAsset(from:image)}}catch{model.problem=L("error_native")}}}.buttonStyle(.bordered)
                }
            }
        }.padding().task{images=(0..<3).map{StoryRenderer.render($0,rows:model.lifetime)}}
        .sheet(isPresented:$sharing){if images.count==3{ShareSheet(image:images[variant])}}
    }
}
