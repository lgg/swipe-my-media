import itertools
import sys
import unittest
from pathlib import Path
sys.path.insert(0,str(Path(__file__).parents[1]))
import release_plan as p

class ReleasePlanTests(unittest.TestCase):
    def test_all_seven_intents(self):
        old={"android":("1.0.4",5),"ios":("1.0.4",5)}
        for count in range(1,4):
            for group in itertools.combinations(sorted(p.COMPONENTS),count):
                native=set(group)&{"android","ios"}
                new={k:("1.1.0",6) if k in native else v for k,v in old.items()}
                intent={"publish":list(group),"tags":{p:f"{p}-v1.1.0" for p in native}}
                publish,checks=p.resolve(intent,[],old,new)
                self.assertEqual(publish,list(group));self.assertEqual(checks,list(group))
    def test_shared_impact_is_not_publication(self):
        old={"android":("1.0.4",5),"ios":("1.0.4",5)}
        new={**old,"android":("1.1.0",6)}
        publish,checks=p.resolve({"publish":["android"],"tags":{"android":"android-v1.1.0"}},["shared/test-fixtures/catalog-contract.json"],old,new)
        self.assertEqual(publish,["android"]);self.assertEqual(checks,["android","ios","website"])
    def test_docs_only(self):
        old={"android":("1.0.4",5),"ios":("1.0.4",5)}
        self.assertEqual(p.resolve({"publish":[]},["docs/PRIVACY.md"],old,old),([],[]))
    def test_same_version_split_and_combined_different_versions(self):
        base={"android":("1.1.0",6),"ios":("1.1.0",6)}
        android={**base,"android":("1.2.0",7)}
        ios={**android,"ios":("1.2.0",7)}
        from release_tags import publication_tags
        self.assertEqual(p.resolve({"publish":["android"],"tags":{"android":"android-v1.2.0"}},[],base,android),(["android"],["android"]))
        self.assertEqual(p.resolve({"publish":["ios"],"tags":{"ios":"ios-v1.2.0"}},[],android,ios),(["ios"],["ios"]))
        self.assertEqual(p.resolve({"publish":["android","ios"],"tags":{"android":"android-v1.2.0","ios":"ios-v1.3.0"}},[],base,{**android,"ios":("1.3.0",7)})[0],["android","ios"])
        for tags in ({},{"ios":"android-v1.2.0"},{"ios":"v1.2.0"},{"ios":"ios-v1.3.0"},{"ios":"ios-v1.2.0","android":"android-v1.2.0"}):
            with self.assertRaises(ValueError):p.resolve({"publish":["ios"],"tags":tags},[],android,ios)
        with self.assertRaises(ValueError):publication_tags({"publish":["ios"],"tag":"v1.2.0"},allow_legacy=False)
        self.assertEqual(publication_tags({"publish":["android","ios"],"tag":"v1.1.0"}),{"android":"v1.1.0","ios":"v1.1.0"})

    def test_invalid_scope(self):
        old={"android":("1.0.4",5),"ios":("1.0.4",5)}
        for intent in ({"publish":["other"]},{"publish":["android"],"tag":None},{"publish":["ios"],"tag":"v1.0.4"},{"publish":["website"],"tag":"v1.1.0"}):
            with self.assertRaises(ValueError):p.resolve(intent,[],old,old)
