import importlib.util
from pathlib import Path
import plistlib
import struct
import sys
import tempfile
import unittest
from unittest.mock import patch


TOOLS = Path(__file__).resolve().parents[1] / "tools"
sys.path.insert(0, str(TOOLS))
SPEC = importlib.util.spec_from_file_location("install_app_icon", TOOLS / "install_app_icon.py")
MODULE = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(MODULE)


class InstallIconTests(unittest.TestCase):
    def test_original_artwork_is_opaque_ios_size(self):
        artwork = TOOLS.parent / "ios/Artwork/AppIcon.png"
        data = artwork.read_bytes()
        self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n")
        width, height, depth, color = struct.unpack(">IIBB", data[16:26])
        self.assertEqual((width, height, depth, color), (1024, 1024, 8, 2))

    def test_installs_catalog_metadata_without_removing_bundle_settings(self):
        with tempfile.TemporaryDirectory() as temporary:
            app = Path(temporary) / "SunshineGame.app"
            app.mkdir()
            plist = app / "Info.plist"
            plist.write_bytes(plistlib.dumps({"CFBundleIdentifier": "test.game", "Custom": True}))
            artwork = Path(temporary) / "icon.png"
            artwork.write_bytes(b"fixture")
            primary = {"CFBundlePrimaryIcon": {"CFBundleIconName": "AppIcon", "CFBundleIconFiles": ["AppIcon60x60"]}}

            def compile_fixture(source, staged, scratch, **kwargs):
                self.assertEqual((source, staged), (artwork, app))
                self.assertEqual(kwargs, {"platform": "iphonesimulator", "minimum_os": "15.0", "full_bleed": True})
                (staged / "Assets.car").write_bytes(b"catalog")
                return {"CFBundleIcons": primary, "CFBundleIcons~ipad": primary}

            with patch.object(MODULE, "compile_icon", side_effect=compile_fixture):
                MODULE.install_icon(app, artwork, "iphonesimulator", "15.0")
            info = plistlib.loads(plist.read_bytes())
            self.assertEqual(info["CFBundleIdentifier"], "test.game")
            self.assertIs(info["Custom"], True)
            self.assertEqual(info["CFBundleIcons"], primary)
            self.assertEqual(info["CFBundleIcons~ipad"], primary)

    def test_missing_icon_metadata_does_not_replace_plist(self):
        with tempfile.TemporaryDirectory() as temporary:
            app = Path(temporary) / "SunshineGame.app"
            app.mkdir()
            plist = app / "Info.plist"
            original = plistlib.dumps({"CFBundleIdentifier": "test.game"})
            plist.write_bytes(original)
            with patch.object(MODULE, "compile_icon", return_value={}):
                with self.assertRaisesRegex(ValueError, "metadata"):
                    MODULE.install_icon(app, Path(temporary) / "icon.png", "iphoneos", "15.0")
            self.assertEqual(plist.read_bytes(), original)


if __name__ == "__main__":
    unittest.main()
