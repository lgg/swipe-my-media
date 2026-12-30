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
                intent={"publish":list(group),"tag":"v1.1.0" if native else None}
                publish,checks=p.resolve(intent,[],old,new)
                self.assertEqual(publish,list(group));self.assertEqual(checks,list(group))
    def test_shared_impact_is_not_publication(self):
        old={"android":("1.0.4",5),"ios":("1.0.4",5)}
        new={**old,"android":("1.1.0",6)}
        publish,checks=p.resolve({"publish":["android"],"tag":"v1.1.0"},["shared/test-fixtures/catalog-contract.json"],old,new)
        self.assertEqual(publish,["android"]);self.assertEqual(checks,["android","ios","website"])
    def test_docs_only(self):
        old={"android":("1.0.4",5),"ios":("1.0.4",5)}
        self.assertEqual(p.resolve({"publish":[]},["docs/PRIVACY.md"],old,old),([],[]))
    def test_invalid_scope(self):
        old={"android":("1.0.4",5),"ios":("1.0.4",5)}
        for intent in ({"publish":["other"]},{"publish":["android"],"tag":None},{"publish":["ios"],"tag":"v1.0.4"},{"publish":["website"],"tag":"v1.1.0"}):
            with self.assertRaises(ValueError):p.resolve(intent,[],old,old)
