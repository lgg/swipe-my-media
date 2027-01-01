import SwiftUI
import CryptoKit
struct AnalysisView:View {
    @ObservedObject var model:AppModel
    let duplicates:Bool
    @Environment(\.dismiss) var dismiss
    @State var exact:[DuplicateGroup]=[]
    @State var series:[[Candidate]]=[]
    @State var scanning=true
    @State var progress=0
    @State var total=0
    @State var unreadable=0
    @State var selected=Set<String>()
    @State var seriesIndex=0
    @State var duel:DuelState?
    @State var revisions:[String:Int64?]=[:]
    @State var confirm=false
    @State private var warned=false
    @State private var confirmedSelection=Set<String>()
    private func losesAllCopies(_ ids:Set<String>)->Bool{
        let surviving=Set(model.rows.filter{$0.present&&$0.decision != Decision.pending.rawValue&&$0.revised==(revisions[$0.id] ?? nil)}.map(\.id))
        return AnalysisRules.losesAllCopies(exact,selected:ids,surviving:surviving)
    }
    @State var preview:AssetRow?
    private let checkpoint=DuelStore()
    private func key(_ group:[Candidate])->String{
        let text=group.map{"\($0.id):\(String(describing:revisions[$0.id] ?? nil))"}.joined(separator:"\u{0}")
        return "duel."+SHA256.hash(data:Data(text.utf8)).map{String(format:"%02x",$0)}.joined()
    }
    private func setDuel(_ group:[Candidate],_ next:DuelState){
        do{try checkpoint.save(key(group),next);duel=next}catch{model.problem=L("error_state")}
    }
    var body:some View {
        VStack{
            HStack{IconButton(mark:.back,label:L("back")){dismiss()};Text(L(duplicates ? "duplicates":"series")).font(.headline);Spacer()}
            if scanning{
                ProgressView(value:total>0 ? Double(progress)/Double(total):0)
                Text(countText(progress,total))
            }else{
                if unreadable>0{Text(String(format:L("analysis_unavailable"),unreadable)).font(.caption)}
                if duplicates{
                    if exact.isEmpty{Text(L("no_groups"))}
                    else{
                        let groups=exact.map{group in (group,group.items.compactMap{item -> AssetRow? in
                            guard var row=model.rows.first(where:{$0.id==item.id&&$0.present&&$0.revised==(revisions[item.id] ?? nil)}) else{return nil}
                            row.bytes=row.bytes ?? item.bytes;return row
                        })}.filter{$0.1.count>1}.map{group,rows in
                            (DuplicateGroup(digest:group.digest,items:group.items.filter{item in rows.contains{$0.id==item.id}}),rows)
                        }
                        let validIDs=Set(groups.flatMap{$0.1}.filter{$0.decision != Decision.pending.rawValue}.map(\.id))
                        let extras=groups.flatMap{entry in entry.1.filter{$0.id != entry.0.suggested.id}}
                        if groups.isEmpty{Text(L("no_groups")).onAppear{selected.removeAll()}}
                        else{
                        VStack(spacing:8){
                            AlignedMetrics(values:[groups.count.formatted(),queueSize(extras)],labels:[L("duplicate_groups"),L("extra_copies")])
                            Button{selected=Set(extras.filter{$0.decision != Decision.pending.rawValue}.map(\.id))}label:{Text(L("auto_select_extra")).multilineTextAlignment(.center).frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.borderedProminent)
                            Text(L("auto_select_explanation")).font(.caption).multilineTextAlignment(.center)
                        }.padding(12).background(.primary.opacity(0.06),in:RoundedRectangle(cornerRadius:12))
                        GutterScrollView{LazyVStack(alignment:.leading,spacing:12){
                            ForEach(groups.indices,id:\.self){index in
                                let (group,rows)=groups[index]
                                HStack{
                                    Text(String(format:L("duplicate_group"),index+1)).font(.headline)
                                    Spacer()
                                    Text(String(format:L("identical_files"),rows.count)).font(.caption)
                                    Text(String(format:L("group_total"),queueSize(rows))).font(.caption2).padding(5).background(.primary.opacity(0.06),in:Capsule())
                                }
                                LazyVGrid(columns:[GridItem(.adaptive(minimum:245),spacing:8)],spacing:8){
                                    ForEach(rows){row in
                                        ReviewCard(row:row,model:model,selected:selected.contains(row.id),toggle:{if row.decision != Decision.pending.rawValue{if !selected.insert(row.id).inserted{selected.remove(row.id)}}},preview:{preview=row},recommended:row.id==group.suggested.id,selectable:row.decision != Decision.pending.rawValue)
                                    }
                                }
                            }
                        }}.padding(.horizontal,-16)
                        .onChange(of:validIDs){ids in selected.formIntersection(ids)}
                        SelectionFooter(rows:groups.flatMap{$0.1}.filter{selected.contains($0.id)&&$0.decision != Decision.pending.rawValue}){selected.removeAll()}
                        Button{confirmedSelection=selected.intersection(validIDs);warned=losesAllCopies(confirmedSelection);confirm=true}label:{Text(L("add_deletion_queue")).frame(maxWidth:.infinity,minHeight:44)}.buttonStyle(.borderedProminent).disabled(selected.intersection(validIDs).isEmpty)
                        }
                    }
                }else if seriesIndex>=series.count {Text(L("no_groups"))}
                else if let duel {
                    let group=series[seriesIndex],ids=group.map(\.id)
                    if duel.step.next<group.count,let a=group.first(where:{$0.id==duel.step.champion}){
                        let b=group[duel.step.next]
                        Text(countText(duel.step.next,group.count-1))
                        HStack{
                            ForEach([a,b]){item in
                                VStack{Button{preview=model.rows.first{$0.id==item.id}}label:{PhotoThumbnail(id:item.id,library:model.photos,revision:model.indexedRow(item.id)?.revised,indexGeneration:model.indexedRow(item.id)?.indexGeneration ?? 0).contentShape(Rectangle())}.buttonStyle(.plain);Button(L("keep")){setDuel(group,duel.choose(ids,item.id==a.id ? .left:.right))}}
                            }
                        }
                        HStack{
                            Button(L("keep_both")){setDuel(group,duel.choose(ids,.both))}
                            Button(L("skip")){setDuel(group,duel.choose(ids,.skip))}
                            Button(L("undo")){setDuel(group,duel.reverse())}.disabled(duel.undo.isEmpty)
                        }
                    }else{
                        Text(L("review"))
                        GutterScrollView{ForEach(group){item in
                            let status=duel.selected.contains(item.id) ? "trash":duel.step.untouched.contains(item.id) ? "unsorted":"keep"
                            itemRow(item,status:status,checked:duel.selected.contains(item.id)){
                                var next=duel
                                if !next.selected.insert(item.id).inserted{next.selected.remove(item.id)}
                                setDuel(group,next)
                            }
                        }}
                        Button(L("select_rejected")){var next=duel;next.selected=duel.proposed(ids);setDuel(group,next)}
                        HStack{Button(L("undo")){setDuel(group,duel.reverse())}.disabled(duel.undo.isEmpty);Button(L("confirm")){confirm=true}.buttonStyle(.borderedProminent)}
                    }
                }
            }
        }.padding(16)
        .onChange(of:model.rows){rows in if duplicates{selected.formIntersection(Set(rows.filter{$0.present&&$0.decision != Decision.pending.rawValue&&$0.revised==(revisions[$0.id] ?? nil)}.map(\.id)))}}
        .task {
            let analyzer=LocalAnalysis(library:model.photos,database:model.store)
            let ids=Set(model.scoped.map(\.id))
            let rows=model.rows.filter{ids.contains($0.id)&&(duplicates||$0.decision==Decision.unsorted.rawValue)}
            revisions=Dictionary(uniqueKeysWithValues:rows.map{($0.id,$0.revised)})
            if duplicates{let result=await analyzer.duplicates(rows,sync:model.preferences.systemFavorites){a,b in progress=a;total=b};exact=result.0;unreadable=result.1}
            else{
                let result=await analyzer.series(rows,sync:model.preferences.systemFavorites){a,b in progress=a;total=b};series=result.0;unreadable=result.1
                if let group=series.first{duel=checkpoint.read(key(group),ids:group.map(\.id))}
            }
            scanning=false
        }
        .fullScreenCover(item:$preview){FullscreenPreview(row:$0,model:model)}
        .alert(L(duplicates ? (warned ? "no_survivor":"add_deletion_queue"):"duel_confirm"),isPresented:$confirm){
            Button(L("confirm")){
                if duplicates{
                    let groupsToProtect:[Set<String>]=warned ? []:exact.map{Set($0.items.map(\.id))}
                    if model.commitAnalysis(trash:confirmedSelection,keep:[],revisions:revisions,protectedGroups:groupsToProtect){dismiss()}
                }
                else if let duel{
                    let group=series[seriesIndex]
                    let keep=Set(group.map(\.id)).subtracting(duel.selected).subtracting(duel.step.untouched)
                    if model.commitAnalysis(trash:duel.selected,keep:keep,revisions:revisions){
                        checkpoint.clear(key(group));seriesIndex+=1
                        if seriesIndex<series.count{let next=series[seriesIndex];self.duel=checkpoint.read(key(next),ids:next.map(\.id))}else{self.duel=nil}
                    }
                }
            }
            Button(L("cancel"),role:.cancel){}
        }
    }
    func itemRow(_ item:Candidate,status:String?,checked:Bool,toggle:@escaping()->Void)->some View {
        HStack{
            Button{preview=model.rows.first{$0.id==item.id}}label:{PhotoThumbnail(id:item.id,library:model.photos,revision:model.indexedRow(item.id)?.revised,indexGeneration:model.indexedRow(item.id)?.indexGeneration ?? 0).frame(width:76,height:76).contentShape(Rectangle())}.buttonStyle(.plain)
            VStack(alignment:.leading){Text(model.rows.first{$0.id==item.id}?.name ?? "");if let status{Text(L(status)).font(.caption)}}
            Spacer()
            Button(action:toggle){AppIcon(mark:checked ? .keep:.empty,label:L("mark_selected"))}
        }
    }
}
