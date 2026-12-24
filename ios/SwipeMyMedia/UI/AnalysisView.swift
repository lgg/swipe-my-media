import SwiftUI
struct AnalysisView:View {
    @ObservedObject var model:AppModel
    let duplicates:Bool
    @Environment(\.dismiss) var dismiss
    @State var exact:[DuplicateGroup]=[]
    @State var series:[[Candidate]]=[]
    @State var scanning=true
    @State var progress=0
    @State var total=0
    @State var selected=Set<String>()
    @State var winners=Set<String>()
    @State var seriesIndex=0
    @State var comparison=1
    @State var confirm=false
    @State var preview:AssetRow?
    var body:some View {
        VStack{
            HStack{IconButton(mark:.back,label:L("back")){dismiss()};Text(L(duplicates ? "duplicates":"series")).font(.headline);Spacer()}
            if scanning{
                ProgressView(value:total>0 ? Double(progress)/Double(total):0)
                Text(countText(progress,total))
            }else if duplicates{
                if exact.isEmpty{Text(L("no_groups"))}
                else{
                    Text(byteText(exact.compactMap(\.extraBytes).reduce(0,+)))
                    Button(L("select_extra")){selected=Set(exact.flatMap{group in group.items.filter{$0.id != group.suggested.id}.map(\.id)})}
                    ScrollView{LazyVStack(alignment:.leading,spacing:12){
                        ForEach(exact){group in
                            VStack(alignment:.leading){
                                Text(countText(group.items.count-1,group.items.count))
                                ForEach(group.items){item in itemRow(item,suggested:item.id==group.suggested.id)}
                            }.padding().background(.primary.opacity(0.06)).clipShape(RoundedRectangle(cornerRadius:12))
                        }
                    }}
                    Button(L("mark_selected")){confirm=true}.buttonStyle(.borderedProminent).disabled(selected.isEmpty)
                }
            }else if seriesIndex>=series.count {Text(L("no_groups"))}
            else {
                let group=series[seriesIndex]
                if comparison<group.count {
                    let a=group.first(where:{winners.contains($0.id)}) ?? group[comparison-1]
                    let b=group[comparison]
                    HStack{
                        ForEach([a,b]){item in
                            VStack{PhotoThumbnail(id:item.id,library:model.photos).onTapGesture{preview=model.rows.first{$0.id==item.id}};Button(L("keep")){winners.insert(item.id);comparison+=1}}
                        }
                    }
                    HStack{
                        Button(L("keep_both")){winners.insert(a.id);winners.insert(b.id);comparison+=1}
                        Button(L("skip")){winners.insert(a.id);winners.insert(b.id);comparison+=1}
                        Button(L("undo")){if comparison>1{comparison-=1;winners.removeAll()}}
                    }
                }else {
                    Text(L("review"))
                    ScrollView{ForEach(group){item in itemRow(item,suggested:winners.contains(item.id))}}
                    Button(L("select_rejected")){selected=Set(group.filter{!winners.contains($0.id)}.map(\.id))}
                    Button(L("confirm")){confirm=true}.buttonStyle(.borderedProminent)
                }
            }
        }.padding()
        .task {
            let analyzer=LocalAnalysis(library:model.photos,database:model.store)
            let ids=Set(model.scoped.map(\.id))
            let rows=model.rows.filter{ids.contains($0.id)}
            if duplicates{exact=await analyzer.duplicates(rows){a,b in progress=a;total=b}}
            else{series=await analyzer.series(rows){a,b in progress=a;total=b}}
            scanning=false
        }
        .sheet(item:$preview){FullPhoto(row:$0,model:model)}
        .alert(L("mark_selected"),isPresented:$confirm){
            Button(L("confirm")){
                if duplicates{model.commitAnalysis(trash:selected,keep:[]);dismiss()}
                else{model.commitAnalysis(trash:selected,keep:Set(series[seriesIndex].map(\.id)).subtracting(selected));seriesIndex+=1;comparison=1;winners=[];selected=[]}
            }
            Button(L("cancel"),role:.cancel){}
        }
    }
    func itemRow(_ item:Candidate,suggested:Bool)->some View {
        HStack{
            PhotoThumbnail(id:item.id,library:model.photos).frame(width:76,height:76).onTapGesture{preview=model.rows.first{$0.id==item.id}}
            VStack(alignment:.leading){Text(model.rows.first{$0.id==item.id}?.name ?? "");if suggested{Text(L("suggested_keep")).font(.caption)}}
            Spacer()
            Button{if !selected.insert(item.id).inserted{selected.remove(item.id)}}label:{AppIcon(mark:selected.contains(item.id) ? .keep:.empty,label:L("mark_selected"))}
        }
    }
}
