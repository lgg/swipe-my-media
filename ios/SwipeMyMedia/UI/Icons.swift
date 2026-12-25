import SwiftUI

enum Mark:String { case home,trash,stats,settings,guide,history,award,back,undo,more,keep,album,skip,favorite,empty,grid,list,shuffle,series,duplicates,search,mute,sound,play,pause,add,close,reorder }
struct AppIcon: View {
    let mark:Mark
    let label:String
    var color:Color = .primary
    var body: some View {
        Canvas { context,size in
            var p=Path()
            let scale=min(size.width,size.height)/24
            func point(_ x:CGFloat,_ y:CGFloat)->CGPoint{CGPoint(x:x*scale,y:y*scale)}
            func line(_ a:CGFloat,_ b:CGFloat,_ c:CGFloat,_ d:CGFloat){p.move(to:point(a,b));p.addLine(to:point(c,d))}
            func poly(_ values:[CGFloat],close:Bool=false){
                guard values.count>=4 else{return};p.move(to:point(values[0],values[1]))
                for i in stride(from:2,to:values.count,by:2){p.addLine(to:point(values[i],values[i+1]))}
                if close{p.closeSubpath()}
            }
            func rect(_ x:CGFloat,_ y:CGFloat,_ w:CGFloat,_ h:CGFloat){p.addRoundedRect(in:CGRect(x:x*scale,y:y*scale,width:w*scale,height:h*scale),cornerSize:CGSize(width:2*scale,height:2*scale))}
            func circle(_ x:CGFloat,_ y:CGFloat,_ r:CGFloat){p.addEllipse(in:CGRect(x:(x-r)*scale,y:(y-r)*scale,width:2*r*scale,height:2*r*scale))}
            switch mark {
            case .home:rect(3,3,18,18);poly([6,16,10,11,14,15,18,9]);circle(8,7,1.3)
            case .trash:poly([6,7,7,20,17,20,18,7]);line(4,7,20,7);poly([9,7,9,4,15,4,15,7]);line(10,10,10,17);line(14,10,14,17)
            case .stats:rect(3,3,18,18);line(7,16,7,13);line(12,16,12,8);line(17,16,17,11)
            case .settings:line(4,6,20,6);line(4,12,20,12);line(4,18,20,18);circle(9,6,2);circle(15,12,2);circle(10,18,2)
            case .guide:poly([3,4,10,5,12,7,14,5,21,4,21,19,14,20,12,22,10,20,3,19],close:true);line(12,8,12,19)
            case .history:circle(12,12,8);poly([12,7,12,12,16,14]);line(4,4,4,9);line(4,4,9,4)
            case .award:poly([12,3,17,6,20,12,17,17,12,20,7,17,4,12,7,6],close:true);poly([9,12,11,14,15,10])
            case .back:poly([12,5,5,12,12,19]);line(5,12,21,12)
            case .undo:poly([9,4,3,10,9,16]);p.move(to:point(3,10));p.addCurve(to:point(13,20),control1:point(22,4),control2:point(24,20))
            case .more:for x in [CGFloat(5),12,19]{circle(x,12,1.2)}
            case .keep:rect(3,3,18,18);poly([7,12,10,15,17,8])
            case .album:poly([3,7,3,20,21,20,21,7,13,7,11,4,3,4],close:true);line(8,13,16,13);line(12,9,12,17)
            case .skip:poly([4,5,14,12,4,19],close:true);line(19,5,19,19)
            case .favorite:p.move(to:point(12,20));p.addCurve(to:point(9,5),control1:point(-1,12),control2:point(3,3));poly([9,5,12,8,15,5]);p.addCurve(to:point(12,20),control1:point(21,3),control2:point(25,12))
            case .empty:rect(4,5,16,14);line(8,15,16,9)
            case .grid:for x in [CGFloat(3),13]{for y in [CGFloat(3),13]{rect(x,y,8,8)}}
            case .list:for y in [CGFloat(5),12,19]{circle(5,y,1);line(9,y,21,y)}
            case .shuffle:poly([3,6,8,6,16,18,21,18]);poly([17,14,21,18,17,22]);poly([3,18,8,18,16,6,21,6]);poly([17,2,21,6,17,10])
            case .series:rect(2,5,9,14);rect(13,5,9,14);poly([4,15,7,10,9,14]);poly([15,15,18,10,20,14])
            case .duplicates:rect(3,3,13,13);rect(8,8,13,13)
            case .search:circle(10,10,6);line(15,15,21,21)
            case .mute,.sound:poly([3,9,7,9,12,5,12,19,7,15,3,15],close:true);if mark == .mute{line(16,9,21,15);line(21,9,16,15)}else{poly([15,8,18,12,15,16]);poly([19,5,22,12,19,19])}
            case .play:poly([6,4,20,12,6,20],close:true)
            case .pause:line(9,5,9,19);line(15,5,15,19)
            case .add:line(5,12,19,12);line(12,5,12,19)
            case .close:line(6,6,18,18);line(18,6,6,18)
            case .reorder:for y in [CGFloat(7),12,17]{line(5,y,19,y)}
            }
            context.stroke(p,with:.color(color),style:StrokeStyle(lineWidth:1.75*scale,lineCap:.round,lineJoin:.round))
        }
        .frame(width:24,height:24).accessibilityLabel(label)
    }
}
extension Section {
    var label:String { L(self == .deletionQueue ? "deletion_queue":rawValue) }
    var icon:Mark { switch self {case .home:return .home;case .deletionQueue:return .trash;case .statistics:return .stats;case .settings:return .settings;case .guide:return .guide;case .history:return .history;case .achievements:return .award} }
}
extension SortAction {
    var icon:Mark { switch self {case .keep:return .keep;case .album:return .album;case .skip:return .skip;case .trash:return .trash;case .favorite:return .favorite;case .none:return .empty} }
    var label:String { L(rawValue) }
    var tint:Color {switch self{case .keep:return Color(rgb:0x26B96A);case .album:return Color(rgb:0x409CFF);case .skip:return Color(rgb:0xFF9F0A);case .trash:return Color(rgb:0xFF453A);case .favorite:return Color(rgb:0xF472B6);case .none:return .gray}}
}
extension Scope {
    var label:String { L(self == .screenRecordings ? "screen_recordings":rawValue) }
}
