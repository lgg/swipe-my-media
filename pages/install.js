"use strict";
const byId=id=>document.getElementById(id);
function platform(name){
    for(const key of ["android","ios"]){
        byId(key).hidden=key!==name;
        byId(key+"-tab").setAttribute("aria-pressed",String(key===name));
    }
}
const ua=navigator.userAgent;
platform(/iPad|iPhone|iPod/.test(ua)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1)?"ios":"android");
byId("android-tab").addEventListener("click",()=>platform("android"));
byId("ios-tab").addEventListener("click",()=>platform("ios"));
for(const button of document.querySelectorAll("[data-copy]")){
    button.addEventListener("click",async()=>{
        const input=byId(button.dataset.copy);
        try{await navigator.clipboard.writeText(input.value);button.textContent="Copied";}
        catch{input.focus();input.select();}
    });
}
function link(id,url){const a=byId(id);a.href=url;a.hidden=false;}
fetch("release.json",{cache:"no-cache"}).then(response=>{if(!response.ok)throw Error("release unavailable");return response.json();}).then(data=>{
    if(!/^v\d+\.\d+\.\d+$/.test(data.tag))throw Error("invalid release");
    const base="https://github.com/lgg/swipe-my-media/releases/download/"+data.tag+"/";
    byId("version").textContent=data.tag;
    link("apk",base+"SwipeMyMedia-android.apk");link("ipa",base+"SwipeMyMedia-ios.ipa");
    link("checksums",base+"SHA256SUMS.txt");
    const source=byId("source").value;
    link("altstore","altstore://source?url="+encodeURIComponent(source));
    link("sidestore","sidestore://source?url="+encodeURIComponent(source));
    link("livecontainer","livecontainer://install?url="+encodeURIComponent(base+"SwipeMyMedia-ios.ipa"));
}).catch(()=>{byId("version").textContent="No verified release available";});
