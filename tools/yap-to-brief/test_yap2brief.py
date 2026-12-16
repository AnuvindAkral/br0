import unittest

from yap2brief import parse_brief, to_markdown


class Yap2BriefTests(unittest.TestCase):
    def test_dictation_insertion_request(self):
        text = (
            "Bro I want it to paste wherever I am, like at my cursor not on top. "
            "Don't put it in password fields. Actually no wait, it should work in any page I'm on. "
            "Test it properly and make sure it runs."
        )
        brief = parse_brief(text)
        self.assertIn("cursor", brief["goal"].lower())
        self.assertTrue(any("password" in item.lower() for item in brief["dont"]))
        self.assertTrue(any("no wait" in item.lower() for item in brief["corrections"]))
        self.assertTrue(any("like at" in item.lower() for item in brief["analogy"]))

    def test_ethernet_laptop_request(self):
        text = (
            "What if I get an Ethernet cable and keep the SS stuff downstairs near the modem? "
            "Would that give faster internet as well? I have solar so electricity is not a problem."
        )
        brief = parse_brief(text)
        self.assertTrue(brief["questions"])
        self.assertIn("Ethernet", " ".join(brief["sentences"]))

    def test_numbers_and_references(self):
        text = (
            "Download qwen3:8b and the coder model for the ASUS TUF, "
            "about 5 GB each at 30 Mbps, and don't spend tokens."
        )
        brief = parse_brief(text)
        self.assertTrue(any("5 GB" in n for n in brief["numbers"]))
        self.assertTrue(any("30" in n for n in brief["numbers"]))
        self.assertTrue(any("don't" in item.lower() for item in brief["dont"]))

    def test_multi_domain_request_routes_to_swarm(self):
        brief = parse_brief(
            "Research what people are using, build the upgrade, and test it properly with swarms."
        )
        self.assertEqual(brief["routing"]["mode"], "swarm")
        self.assertGreaterEqual(brief["routing"]["workers"], 3)

    def test_device_request_routes_solo_with_device(self):
        brief = parse_brief("Connect the laptop to Wi-Fi near the modem and check screen recording permission.")
        self.assertEqual(brief["routing"]["mode"], "solo+device")

    def test_single_task_routes_solo(self):
        brief = parse_brief("Fix this typo in the README.")
        self.assertEqual(brief["routing"]["mode"], "solo")

    def test_markdown_shape(self):
        brief = parse_brief("Build the thing. Don't break the old files.")
        md = to_markdown(brief)
        for heading in ["## Goal", "## Do", "## Don't / exclusions", "## Acceptance"]:
            self.assertIn(heading, md)


if __name__ == "__main__":
    unittest.main()
