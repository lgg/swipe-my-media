"use strict";
const byId=id=>document.getElementById(id);
function platform(name){
    for(const key of ["android","ios"]){
        byId(key).hidden=key!==name;
        byId(key+"-tab").setAttribute("aria-pressed",String(key===name));
    }
}
const ua=navigator.userAgent;
const requestedPlatform=globalThis.location?.hash?.slice(1);
platform(["android","ios"].includes(requestedPlatform)?requestedPlatform:(/iPad|iPhone|iPod/.test(ua)||(navigator.platform==="MacIntel"&&navigator.maxTouchPoints>1)?"ios":"android"));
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
function releaseVersion(tag,platform){
    const match=typeof tag==="string"&&/^(?:(android|ios)-)?v(\d+\.\d+\.\d+)$/.exec(tag);
    if(!match||(match[1]&&match[1]!==platform))throw Error("invalid release");
    return match[2];
}
function releaseLinks(data,source){
    const split=typeof data==="object"&&data!==null&&("android" in data||"ios" in data);
    const androidTag=typeof data==="string"?data:split?data.android?.tag:data.tag;
    const iosTag=typeof data==="string"?data:split?data.ios?.tag:data.tag;
    const tag=androidTag;
    const androidVersion=releaseVersion(androidTag,"android"), iosVersion=releaseVersion(iosTag,"ios");
    if(split&&((data.android.version!==undefined&&data.android.version!==androidVersion)||(data.ios.version!==undefined&&data.ios.version!==iosVersion)))throw Error("invalid release version");
    if(source!=="https://lgg.github.io/swipe-my-media/source.json")throw Error("invalid source");
    const base="https://github.com/lgg/swipe-my-media/releases/download/"+tag+"/";
    const iosBase="https://github.com/lgg/swipe-my-media/releases/download/"+iosTag+"/";
    const ipa=iosBase+"SwipeMyMedia-ios.ipa";
    return {
        apk:base+"SwipeMyMedia-android.apk",ipa,checksums:base+"SHA256SUMS.txt",ioschecksums:iosBase+"SHA256SUMS.txt",
        altstore:"altstore://source?url="+encodeURIComponent(source),
        sidestore:"sidestore://source?url="+encodeURIComponent(source),
        livecontainer:"livecontainer://install?url="+encodeURIComponent(ipa),
        feather:"feather://source/"+source,ksign:"ksign://source/"+source,nexstore:"nexstore://source/"+source,
        ensign:"enq-app://source/"+source,batsign:"batsign://source/"+source,signos:"signos://source/"+source,
        trollstore:"apple-magnifier://install?url="+encodeURIComponent(ipa)
    };
}
fetch("release.json",{cache:"no-cache"}).then(response=>{if(!response.ok)throw Error("release unavailable");return response.json();}).then(data=>{
    const links=releaseLinks(data,byId("source").value);
    for(const [id,url] of Object.entries(links))link(id,url);
    const a=releaseVersion(data.android?.tag??data.tag,"android"), i=releaseVersion(data.ios?.tag??data.tag,"ios");
    byId("version").textContent=a===i?"v"+a:"Android v"+a+" · iOS v"+i;
    byId("more-installers").hidden=false;
}).catch(()=>{byId("version").textContent="No verified release available";});
