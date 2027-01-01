"""Static cross-platform contract tests (native behavior is covered by platform suites)."""
import json
import plistlib
import re
import struct
import unittest
import xml.etree.ElementTree as ET
from pathlib import Path

ROOT = Path(__file__).resolve().parents[2]

class ContractTests(unittest.TestCase):
    def test_platform_identity_and_minimum_targets(self):
        gradle = (ROOT / "android/app/build.gradle.kts").read_text()
        project = (ROOT / "ios/project.yml").read_text()
        self.assertIn('applicationId = "io.github.lgg.swipemymedia"', gradle)
        self.assertIn("minSdk = 30", gradle)
        self.assertIn("PRODUCT_BUNDLE_IDENTIFIER: io.github.lgg.swipemymedia", project)
        self.assertIn('iOS: "16.0"', project)
        info = plistlib.loads((ROOT / "ios/SwipeMyMedia/Info.plist").read_bytes())
        self.assertIn("NSPhotoLibraryUsageDescription", info)
        self.assertIn("io.github.lgg.swipemymedia.threshold", info["BGTaskSchedulerPermittedIdentifiers"])

    def test_localization_resource_references(self):
        main = ROOT / "android/app/src/main"
        all_keys = []
        for resource in (main / "res/values").glob("*.xml"):
            all_keys += [n.attrib["name"] for n in ET.parse(resource).getroot() if n.tag in ("string", "plurals")]
        self.assertEqual(len(all_keys), len(set(all_keys)))
        for file in main.rglob("*.kt"):
            keys = re.findall(r"(?<!android\.)R\.string\.(\w+)", file.read_text(encoding="utf-8"))
            self.assertFalse(set(keys).difference(all_keys), file)
            source = file.read_text(encoding="utf-8")
            if keys and "import io.github.lgg.swipemymedia.*" in source:
                self.assertIn("import io.github.lgg.swipemymedia.R\n", source, file)
            self.assertNotRegex(source, r"@Composable\(", file)
        ios = ROOT / "ios/SwipeMyMedia"
        swift_keys = re.findall(r'^"([^"]+)"\s*=', (ios / "en.lproj/Localizable.strings").read_text(encoding="utf-8"), re.M)
        self.assertEqual(len(swift_keys), len(set(swift_keys)))
        for file in ios.rglob("*.swift"):
            keys = re.findall(r'\bL\("([^"\\]+)"\)', file.read_text(encoding="utf-8"))
            self.assertFalse(set(keys).difference(swift_keys), file)

    def test_settings_search_aliases_and_durable_drop(self):
        android = ROOT / "android/app/src/main"
        keywords = {n.attrib["name"]: n.text for n in ET.parse(android / "res/values/settings_keywords.xml").getroot()}
        ios = ROOT / "ios/SwipeMyMedia"
        swift = (ios / "en.lproj/Localizable.strings").read_text(encoding="utf-8")
        for key, phrase in (("keywords_access", "App permissions"), ("keywords_navigation", "Enabled navigation items"), ("keywords_navigation", "Disabled navigation items")):
            self.assertIn(phrase, keywords[key])
            self.assertRegex(swift, rf'"{key}"\s*=\s*"[^"]*{phrase}')
        self.assertIn("NavigationOrder.committed", (ios / "UI/SettingsView.swift").read_text())
        self.assertIn("NavigationOrder.committed", (android / "java/io/github/lgg/swipemymedia/ui/Settings.kt").read_text())
        self.assertIn("permissionSnapshot.canVerifyMissing", (android / "java/io/github/lgg/swipemymedia/AppController.kt").read_text())

    def test_approved_icon_format(self):
        master = ROOT / "shared/assets/app-icon.png"
        appicon = ROOT / "ios/SwipeMyMedia/Assets.xcassets/AppIcon.appiconset/app-icon.png"
        def png_header(path):
            with path.open("rb") as stream:
                header=stream.read(29)
            self.assertEqual(header[:8], b"\x89PNG\r\n\x1a\n")
            return struct.unpack(">IIBB", header[16:26])
        self.assertEqual(png_header(master)[:2], (1254,1254))
        self.assertEqual(png_header(appicon)[:2], (1024,1024))
        self.assertEqual(png_header(appicon)[3], 2)  # opaque truecolor
        for path in ("android/app/src/main/res/drawable/app_icon.png",
                     "ios/SwipeMyMedia/Assets.xcassets/Brand.imageset/app-icon.png","pages/app-icon.png"):
            self.assertEqual((ROOT / path).read_bytes(), master.read_bytes())

    def test_installation_routes(self):
        page = (ROOT / "pages/index.html").read_text(encoding="utf-8")
        script = (ROOT / "pages/install.js").read_text(encoding="utf-8")
        self.assertIn("obtainium://app/", page)
        self.assertIn("https://apps.obtainium.imranr.dev/redirect?r=", (ROOT / "README.md").read_text())
        self.assertIn("https://lgg.github.io/swipe-my-media/source.json", page)
        for route in ("altstore://source?url=", "sidestore://source?url=", "livecontainer://install?url="):
            self.assertIn(route, script)
        for file in ("SwipeMyMedia-android.apk", "SwipeMyMedia-ios.ipa", "SHA256SUMS.txt"):
            self.assertIn(file, script)
        self.assertIn("encodeURIComponent", script)

    def test_issue4_web_and_localized_wizard_contract(self):
        page=(ROOT / "pages/index.html").read_text(encoding="utf-8")
        self.assertIn("memories that matter</h1>", page)
        self.assertIn('created by <a href="https://github.com/lgg">lgg</a>', page)
        self.assertIn("Star Project on GitHub", page)
        keys={"welcome_description","welcome_defaults","welcome_customize","welcome_keep","wizard_demo","wizard_swipes","wizard_catalogs","finish_setup","reset_gestures_prompt","reset_navigation_prompt","review_sorted","unknown_filename"}
        keys.update("wizard_"+step+"_description" for step in ("appearance","access","swipes","catalogs","albums","playback","achievements","notifications"))
        root=ET.parse(ROOT / "android/app/src/main/res/values/strings.xml").getroot()
        android={n.attrib["name"] for n in root if n.tag=="string"}
        ios=set(re.findall(r'^"([^"]+)"\s*=', (ROOT / "ios/SwipeMyMedia/en.lproj/Localizable.strings").read_text(encoding="utf-8"),re.M))
        self.assertFalse(keys-android)
        self.assertFalse(keys-ios)

    def test_release_gates_and_signing_configuration(self):
        ci = (ROOT / ".github/workflows/ci.yml").read_text()
        release = (ROOT / ".github/workflows/release.yml").read_text()
        self.assertIn("runs-on: windows-2022", ci)
        self.assertIn("runs-on: macos-15", ci)
        self.assertIn("Xcode_26.3.app", ci)
        self.assertNotIn("self-hosted", ci)
        self.assertEqual(set(re.findall(r"secrets\.(ANDROID_\w+)", ci)),
                         {"ANDROID_KEYSTORE_BASE64","ANDROID_KEYSTORE_PASSWORD","ANDROID_KEY_ALIAS","ANDROID_KEY_PASSWORD"})
        self.assertIn("--ks-type PKCS12", ci)
        self.assertIn("retention-days: 7", ci)
        promotion=(ROOT/"scripts/promote_release.py").read_text()
        verification=(ROOT/"scripts/verify_publication.py").read_text()
        self.assertIn("Verified source tree differs from master", promotion)
        self.assertIn("Artifact revision mismatch", promotion)
        self.assertIn("refusing replacement", promotion)
        self.assertNotIn("assembleRelease", release)
        self.assertNotIn("xcodebuild build", release)
        self.assertIn("Published checksum mismatch", verification)
        self.assertIn("needs: [promote, verify-publication, route]", release)
        self.assertIn("Branch changed; refusing to delete unverified work", release)
        self.assertIn("Expected a stable public release", verification)

    def test_shared_fixture_is_well_formed(self):
        fixture = json.loads((ROOT / "shared/test-fixtures/catalog-contract.json").read_text())
        ids = [row["id"] for row in fixture["assets"]]
        self.assertEqual(len(ids), len(set(ids)))
        for order in fixture["orders"].values():
            self.assertEqual(set(order), set(ids))

    def test_issue6_visible_settings_and_wizard_contract(self):
        ios=(ROOT / "ios/SwipeMyMedia/UI/SettingsView.swift").read_text(encoding="utf-8")
        android=(ROOT / "android/app/src/main/java/io/github/lgg/swipemymedia/ui/Settings.kt").read_text(encoding="utf-8")
        self.assertIn("Text(title).font",ios)
        self.assertIn("LabeledChoice",ios)
        for key in ("LockedLanguage","FormatChoice","NavigationChoices","ReminderTime"):
            self.assertGreaterEqual(ios.count(key+"("),2,key)
            self.assertGreaterEqual(android.count(key+"("),2,key)
        for url in ("https://t.me/f_contact_bot","https://github.com/lgg","https://github.com/lgg/swipe-my-media"):
            self.assertIn(url,ios)
            self.assertIn(url,android)
        self.assertIn('L("swipe_"+direction.rawValue)',ios)
        self.assertIn("customActions",android)
        self.assertIn("DragGesture(minimumDistance:0",ios)
        self.assertIn("NavigationOrder.moving(draft",ios)
        self.assertIn("NavigationOrder.moving(draft",android)
        self.assertIn("detectVerticalDragGestures",android)
        self.assertIn("scroll.scrollBy",android)
        self.assertIn("setContentOffset",ios)
        self.assertIn("GutterScrollView",ios)
        self.assertIn("@FocusState",ios)
        self.assertIn("clear_search",ios)
        self.assertIn("clear_search",android)
        self.assertIn("MediaAccessState.FULL",android)
        self.assertIn("case .authorized:",ios)
        self.assertNotIn(".onDrop(of:",ios)
        root=(ROOT / "ios/SwipeMyMedia/UI/SwipeRoot.swift").read_text(encoding="utf-8")
        self.assertNotIn(".popover(isPresented: $overflow",root)
        self.assertIn("SwipeFeedback(action:mapped(translation)",root)
        self.assertIn(".tint(.red)",root)
        kotlin=(ROOT / "android/app/src/main/java/io/github/lgg/swipemymedia/ui/SwipeApp.kt").read_text(encoding="utf-8")
        self.assertIn("Modifier.align(Alignment.Center)",kotlin)
        review=(ROOT / "android/app/src/main/java/io/github/lgg/swipemymedia/ui/ReviewScreens.kt").read_text(encoding="utf-8")
        self.assertIn("containerColor=MaterialTheme.colorScheme.error",review)
        self.assertIn("c.prepareTrash(selection,it)",review)

    def test_android_review_progress_and_navigation_contract(self):
        ui=ROOT / "android/app/src/main/java/io/github/lgg/swipemymedia/ui"
        source="\n".join(p.read_text() for p in ui.glob("*.kt"))
        self.assertNotIn("LinearProgressIndicator(",source)
        self.assertIn("ProgressBarRangeInfo(fraction,0f..1f)",source)
        self.assertIn("ProgressBarRangeInfo.Indeterminate",source)
        self.assertEqual(len(re.findall(r"(?<![A-Za-z])Switch\(",source)),1)
        self.assertNotRegex(source,r"c\.section\s*=(?!=)")
        review=(ui/"ReviewScreens.kt").read_text()
        self.assertIn("ReviewSelection.confirmation(snapshot,validIDs)",review)
        self.assertIn("onlySorted=!entireCatalog",review)
        self.assertIn("c.prefs.sortedMode else c.prefs.queueMode",review)
        self.assertIn("catalog?.reviewGroupsByDate?:true",review)
        self.assertIn("containerColor=MaterialTheme.colorScheme.error",review)

    def test_android_audit_review_resource_and_session_boundaries(self):
        root=ROOT / "android/app/src/main/java/io/github/lgg/swipemymedia"
        settings=(root/"ui/Settings.kt").read_text()
        self.assertIn("decodeResource(context.resources,R.drawable.app_icon",settings)
        self.assertIn("inScaled=false",settings)
        self.assertNotIn("openRawResource(R.drawable",settings)
        controller=(root/"AppController.kt").read_text()
        self.assertIn("reconcileViewerResets(state.resetSorting(confirmedIDs,onlySorted))",controller)
        self.assertIn("reconcileViewerResets(state.returnQueued(ids))",controller)
        self.assertIn("eligibility,viewerScope",controller)
        self.assertIn("scheduleShuffleTimer(snapshot.remainingMillis)",controller)
        self.assertIn("albumOwner==(row.id to row.revised)",controller)

    def test_issue6_android_date_schema_migration_preserves_rows(self):
        import sqlite3
        source=(ROOT / "android/app/src/main/java/io/github/lgg/swipemymedia/data/LibraryDatabase.kt").read_text()
        sql=re.search(r'db.execSQL\("(ALTER TABLE assets ADD COLUMN dateSource[^"]+)"\)',source)
        self.assertIsNotNone(sql)
        db=sqlite3.connect(":memory:")
        try:
            db.execute("CREATE TABLE assets(id TEXT PRIMARY KEY, created INTEGER, decision TEXT)")
            db.execute("INSERT INTO assets VALUES ('shot', NULL, 'PENDING')")
            db.execute(sql.group(1))
            self.assertEqual(db.execute("SELECT id, created, decision, dateSource FROM assets").fetchall(),
                             [('shot',None,'PENDING','LEGACY')])
        finally:
            db.close()
