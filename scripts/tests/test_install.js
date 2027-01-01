"use strict";
const assert=require("node:assert/strict");
const fs=require("node:fs");
const path=require("node:path");
const vm=require("node:vm");
const script=fs.readFileSync(path.join(__dirname,"../../pages/install.js"),"utf8");
const html=fs.readFileSync(path.join(__dirname,"../../pages/index.html"),"utf8");
const source="https://lgg.github.io/swipe-my-media/source.json";
async function fixture(tag,userAgent="iPhone",hash=""){
    const elements=new Map([...html.matchAll(/\bid="([^"]+)"/g)].map(m=>[m[1],{
        hidden:true,attributes:{},callbacks:{},setAttribute(name,value){this.attributes[name]=value;},addEventListener(name,fn){this.callbacks[name]=fn;}
    }]));
    elements.get("source").value=source;
    const context=vm.createContext({
        document:{getElementById:id=>elements.get(id),querySelectorAll:()=>[]},
        navigator:{userAgent,platform:"",maxTouchPoints:0},
        location:{hash},
        fetch:async()=>({ok:true,json:async()=>typeof tag==="object"?tag:{tag}})
    });
    vm.runInContext(script,context);
    await new Promise(resolve=>setImmediate(resolve));
    return {elements,context};
}
(async()=>{
    const obtainium=html.match(/id="obtainium"[^>]+href="([^"]+)"/)[1];
    const config=JSON.parse(decodeURIComponent(obtainium.substring("obtainium://app/".length)));
    const settings=JSON.parse(config.additionalSettings);
    assert.equal(config.id,"io.github.lgg.swipemymedia");
    assert.equal(config.url,"https://github.com/lgg/swipe-my-media");
    assert.equal(settings.versionSource,"source");
    assert.equal(settings.installedVersionMatch,"name");
    assert.equal(settings.versionDetection,true);
    assert.equal(settings.useVersionCodeAsOSVersion,false);
    assert.equal(settings.matchGroupToUse,"$0");
    assert.equal(settings.verifyLatestTag,true);
    assert.equal(settings.fallbackToOlderReleases,true);
    assert.equal(settings.trackOnly,false);
    assert.equal(new RegExp(settings.versionExtractionRegEx).exec("android-v1.2.0")[0],"1.2.0");
    assert.equal(new RegExp(settings.versionExtractionRegEx).exec("v1.1.0")[0],"1.1.0");
    assert.equal(new RegExp(settings.apkFilterRegEx).test("SwipeMyMedia-android.apk"),true);
    assert.equal(new RegExp(settings.apkFilterRegEx).test("SwipeMyMedia-ios.ipa"),false);
    const readme=fs.readFileSync(path.join(__dirname,"../../README.md"),"utf8");
    const redirect=new URL(readme.match(/\[Add to Obtainium\]\((https:[^)]+)\)/)[1]);
    assert.equal(redirect.hostname,"apps.obtainium.imranr.dev");
    assert.equal(redirect.pathname,"/redirect");
    assert.equal(redirect.searchParams.get("r"),obtainium);
    const {elements,context}=await fixture("v23.4.5");
    const ipa="https://github.com/lgg/swipe-my-media/releases/download/v23.4.5/SwipeMyMedia-ios.ipa";
    assert.equal(elements.get("ios").hidden,false);
    assert.equal(elements.get("android").hidden,true);
    elements.get("android-tab").callbacks.click();
    assert.equal(elements.get("android").hidden,false);
    assert.equal(elements.get("ios").hidden,true);
    assert.equal(elements.get("ipa").href,ipa);
    assert.equal(elements.get("version").textContent,"v23.4.5");
    for(const id of ["altstore","sidestore"]){
        const url=new URL(elements.get(id).href);
        assert.equal(url.searchParams.get("url"),source);
        assert.equal(url.hostname,"source");
    }
    for(const [id,scheme] of Object.entries({feather:"feather",ksign:"ksign",nexstore:"nexstore",ensign:"enq-app",batsign:"batsign",signos:"signos"})){
        assert.equal(elements.get(id).href,scheme+"://source/"+source);
        assert.equal(elements.get(id).hidden,false);
    }
    for(const id of ["trollstore","livecontainer"]){
        const url=new URL(elements.get(id).href);
        assert.equal(url.hostname,"install");
        assert.equal(url.searchParams.get("url"),ipa);
    }
    assert.equal(elements.get("more-installers").hidden,false);
    assert.throws(()=>vm.runInContext('releaseLinks("v1.0.0","https://example.org/source.json")',context),/invalid source/);
    const split=await fixture({android:{tag:"v1.1.1"},ios:{tag:"v1.1.2"}});
    assert.match(split.elements.get("apk").href,/v1\.1\.1\/SwipeMyMedia-android\.apk$/);
    assert.match(split.elements.get("ipa").href,/v1\.1\.2\/SwipeMyMedia-ios\.ipa$/);
    assert.match(split.elements.get("ioschecksums").href,/v1\.1\.2\/SHA256SUMS\.txt$/);
    const fromReadme=await fixture({android:{tag:"v1.1.1"},ios:{tag:"v1.1.2"}},"Desktop","#ios");
    assert.equal(fromReadme.elements.get("ios").hidden,false);
    assert.match(fromReadme.elements.get("ipa").href,/v1\.1\.2\/SwipeMyMedia-ios\.ipa$/);
    const androidNew=await fixture({android:{tag:"android-v1.2.0",version:"1.2.0"},ios:{tag:"v1.1.0",version:"1.1.0"}});
    assert.match(androidNew.elements.get("apk").href,/android-v1\.2\.0\/SwipeMyMedia-android\.apk$/);
    assert.match(androidNew.elements.get("ipa").href,/v1\.1\.0\/SwipeMyMedia-ios\.ipa$/);
    assert.equal(androidNew.elements.get("version").textContent,"Android v1.2.0 · iOS v1.1.0");
    const bothNew=await fixture({android:{tag:"android-v1.2.0",version:"1.2.0"},ios:{tag:"ios-v1.2.0",version:"1.2.0"}});
    assert.equal(bothNew.elements.get("version").textContent,"v1.2.0");
    assert.match(bothNew.elements.get("ioschecksums").href,/ios-v1\.2\.0\/SHA256SUMS\.txt$/);
    assert.match(new URL(bothNew.elements.get("livecontainer").href).searchParams.get("url"),/ios-v1\.2\.0\/SwipeMyMedia-ios\.ipa$/);
    for(const invalid of [{android:{tag:"ios-v1.2.0"},ios:{tag:"ios-v1.2.0"}},{android:{tag:"android-v1.2.0",version:"1.2.1"},ios:{tag:"ios-v1.2.0"}}]){
        const result=await fixture(invalid);
        assert.equal(result.elements.get("apk").hidden,true);
        assert.equal(result.elements.get("ipa").hidden,true);
    }
    const incomplete=await fixture({tag:"v1.1.1",android:{tag:"v1.1.2"}});
    assert.equal(incomplete.elements.get("ipa").hidden,true);
    assert.equal(incomplete.elements.get("apk").hidden,true);
    const invalid=await fixture("v1.0.1-rc.1","Android");
    assert.equal(invalid.elements.get("more-installers").hidden,true);
    assert.equal(invalid.elements.get("ipa").hidden,true);
    assert.equal(invalid.elements.get("version").textContent,"No verified release available");
    console.log("Installer routes: dynamic stable release, exact canonical source, encoded queries, platform switch and invalid metadata passed.");
})().catch(error=>{console.error(error);process.exitCode=1;});
