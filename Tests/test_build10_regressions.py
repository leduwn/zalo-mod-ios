#!/usr/bin/env python3
"""Regression tests for Build 10 fixes:
1. Non-recursive ChatEntity.message handling in ZLModAntiRecall.m.
2. Authoritative UndoChatProcessor / ChatUIManager / MessageTableItem hooks.
3. Dynamic ZTabbarProcessor resolution and loop-free layout sync in ZLModGlass.m.
4. Per-cell UISwitch ownership in ZLModUI.m (preventing iOS 26 UICellAccessoryManager crash).
5. Verification of all anchors in Scripts/anchors.txt against dist/Zalo_binary when present.
"""

import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
SOURCES = ROOT / "Sources"
BINARY = ROOT.parent / "dist" / "Zalo_binary"


class Build10RegressionTests(unittest.TestCase):
    def test_anti_recall_never_recurses_on_chat_entity_message(self):
        anti = (SOURCES / "ZLModAntiRecall.m").read_text(encoding="utf-8")

        # Must preserve original IMP and re-entrancy guard for -[ChatEntity message].
        self.assertIn("gOrigChatEntityMessageIMP", anti)
        self.assertIn("gInChatEntityMessageHook", anti)
        self.assertIn("ZLModRawChatMessage", anti)

        # ZLModExtractChatEntityFields must only inspect message when outMessage != NULL,
        # and must not send the hooked 'message' selector via ZLModSafeStringProperty.
        match = re.search(
            r"static void ZLModExtractChatEntityFields\((.*?)\n\}\n",
            anti,
            re.DOTALL,
        )
        self.assertIsNotNone(match, "ZLModExtractChatEntityFields not found")
        body = match.group(1)
        self.assertIn("if (outMessage)", body)
        self.assertNotIn('sel_registerName("message")', body)
        self.assertNotIn('@"message"', body)
        self.assertIn("_originTextRecallMsg", body)

    def test_anti_recall_hooks_real_undo_and_bubble_pipelines(self):
        anti = (SOURCES / "ZLModAntiRecall.m").read_text(encoding="utf-8")
        for symbol in (
            "UndoChatProcessor",
            "updateUndoMessageContent:",
            "updateDBUndoWithChatEntity:undoGlobalId:undoClientId:fromSrc:completion:",
            "updateDBUndoWithChatEntities:completion:",
            "processUndoWithSocketChatEntity:",
            "insertIncomingMsg:completion:",
            "processInsertOfflineMsgs:",
            "displayMessageForChatEntity:",
            "createParserForMessageItemWithText:allowParseAll:",
            "isMessageUndoOrDelete",
        ):
            self.assertIn(symbol, anti, f"missing expected symbol {symbol} in ZLModAntiRecall.m")

        # Live snapshots must survive brief app switches (backgrounding).
        bg_match = re.search(
            r"UIApplicationDidEnterBackgroundNotification.*?usingBlock:\^\(__unused NSNotification \*note\)\s*\{(.*?)\}\];",
            anti,
            re.DOTALL,
        )
        self.assertIsNotNone(bg_match)
        self.assertNotIn("purgeLiveSnapshots", bg_match.group(1))

    def test_ui_switches_are_owned_per_cell_not_shared_dictionary(self):
        ui = (SOURCES / "ZLModUI.m").read_text(encoding="utf-8")
        self.assertNotIn("self.switches", ui)
        self.assertNotIn("*switches;", ui)
        self.assertIn("[cell.accessoryView isKindOfClass:[UISwitch class]]", ui)
        self.assertIn("[sw setOn:[[ZLModPreferences shared] boolForKey:key] animated:NO]", ui)

    def test_glass_locates_tabbar_dynamically_and_avoids_appearance_mutation_in_layout(self):
        glass = (SOURCES / "ZLModGlass.m").read_text(encoding="utf-8")
        self.assertIn("ZTabbarProcessor", glass)
        self.assertIn("updateThemeTabbar", glass)
        self.assertIn("ZLModLocateZaloTabBar", glass)
        self.assertIn("ZLModGlassSyncGeometryOnly", glass)
        self.assertIn("ZLModGlassRemove();", glass)

        layout_match = re.search(
            r'sel_registerName\("viewDidLayoutSubviews"\);.*?ZLModReplaceMethod\(tabCls, layoutSel, 0, "v", \^\(id selfObj\)\s*\{(.*?)\}\)\)',
            glass,
            re.DOTALL,
        )
        self.assertIsNotNone(layout_match)
        layout_body = layout_match.group(1)
        self.assertNotIn("setStandardAppearance", layout_body)
        self.assertNotIn("standardAppearance =", layout_body)
        self.assertIn("ZLModGlassSyncGeometryOnly(NO)", layout_body)
        self.assertIn("selectionLensView", glass)
        self.assertIn("specularRimGradient", glass)
        self.assertIn("tabBar:didSelectItem:", glass)
        self.assertIn("UIGlassEffect", glass)
        self.assertIn("liftedDropletView", glass)
        self.assertIn("ZLModLiquidLensView", glass)
        self.assertIn("capsuleShadowView", glass)
        self.assertNotIn("UIVisualEffectView *liftedDropletView", glass)
        self.assertNotIn("_shadowContainer.transform = CGAffineTransformMakeScale", glass)
        self.assertIn("bottomEdgeEffect", glass)
        self.assertIn("ZSTabMeViewController", glass)
        self.assertIn("additionalSafeAreaInsets", glass)
        self.assertNotIn("~UIRectEdgeTop", glass)
        self.assertIn("viewSafeAreaInsetsDidChange", glass)
        self.assertIn("fziTabMeContainerView:didLayout:", glass)
        self.assertIn("updateBadgeWithUIInfoOnIphone:withBadgeValue:withType:", glass)
        self.assertIn("ZLModGlassTabItemView", glass)
        self.assertIn("UIRectEdgeBottom", glass)
        self.assertIn("handleLiquidTouch:", glass)

    def test_recalled_photo_vault_and_inline_bubble_hooks(self):
        anti = (SOURCES / "ZLModAntiRecall.m").read_text(encoding="utf-8")
        makefile = (ROOT / "Makefile").read_text(encoding="utf-8")
        packager = (ROOT / "Packaging" / "package_ipa.py").read_text(encoding="utf-8")
        self.assertIn("-framework Photos", makefile)
        self.assertIn("NSPhotoLibraryAddUsageDescription", packager)
        # Must NEVER call ZLImageCache (holds internal semaphore _cacheLock -> 0x8BADF00D deadlock!)
        self.assertNotIn("diskImageDataForURL:", anti)
        self.assertNotIn("imageFromCacheForURL:prefix:", anti)
        for symbol in (
            "ZLModAntiRecallMedia",
            "ZLModLooksLikeEncodedImageData",
            "cleanResourceForDeletedChatEntity",
            "chatResourcePath",
            "schedulePhotoFetchForURLs:",
            "ZLModInlinePhotoOverlayView",
            "displayTalkTableItem:shouldRetryDownload:",
            "PHPhotoLibrary",
        ):
            self.assertIn(symbol, anti, f"missing expected photo-recall symbol {symbol}")

    def test_settings_entry_and_vietnamese_ui_with_author_credit(self):
        settings = (SOURCES / "ZLModSettings.m").read_text(encoding="utf-8")
        ui = (SOURCES / "ZLModUI.m").read_text(encoding="utf-8")
        header = (SOURCES / "ZLMod.h").read_text(encoding="utf-8")
        self.assertIn('#define ZLMOD_AUTHOR  @"Duwn"', header)
        self.assertIn("ZLMOD_AUTHOR", ui)
        self.assertIn('@"Tác giả"', ui)
        self.assertIn('@"Zalo Mod"', ui)
        self.assertIn("getArrangedTableContent", settings)
        self.assertIn("BasicSettingCellV2Object", settings)
        self.assertIn("attachToObject:navigationBlock:", settings)
        self.assertIn('@"Zalo Mod"', settings)

    def test_build17_features_and_november_zalo_compatibility(self):
        features = (SOURCES / "ZLModFeatures.m").read_text(encoding="utf-8")
        theme = (SOURCES / "ZLModTheme.m").read_text(encoding="utf-8")
        urifilter = (SOURCES / "ZLModURIFilter.m").read_text(encoding="utf-8")
        anti = (SOURCES / "ZLModAntiRecall.m").read_text(encoding="utf-8")
        compat = (SOURCES / "ZLModCompatibility.m").read_text(encoding="utf-8")
        compat_json = (ROOT / "Resources" / "compatibility.json").read_text(encoding="utf-8")

        for sym in (
            "kZLModAutoHDPhoto",
            "kZLModAutoOriginalPhoto",
            "kZLModAutoHDVideo",
            "kZLModRaiseUploadLimit",
            "kZLModUnlockE2EE",
            "ZCFPickerConfig",
            "enableOriginalPicker",
            "canSendOriginal",
            "canUploadOriginalQuality",
            "enableShowOriginalPhoto",
            "enableVideoHD",
            "isEnableE2ee",
            "UXMediaPickerUnities",
            "getSavedPickerQuality",
            "changePickerQuality:fromEntrypoint:",
        ):
            self.assertIn(sym, features)
        for sym in ("ZLModChatWallpaperManager", "BaseChatTVC", "applyBackGround:", "kZLModChatWallpaperDim"):
            self.assertIn(sym, theme)
        for sym in ("kZLModBlockQoS", "qos-talk.zaloapp.com", "/api/qos/"):
            self.assertIn(sym, urifilter)
        for sym in ("kZLModAntiRecallCompactBadge", "kZLModAntiRecallIgnoreSelf", "_isRecallDelByMySelf"):
            self.assertIn(sym, anti)
        self.assertIn("ZLModCoreHostAnchorsPresent", compat)
        self.assertIn("261102", compat_json)
        self.assertIn("261201", compat_json)

    def test_all_anchors_exist_in_local_zalo_binary_if_present(self):
        if not BINARY.is_file():
            self.skipTest("dist/Zalo_binary not present in this environment")
        blob = BINARY.read_bytes()
        for raw_line in (ROOT / "Scripts" / "anchors.txt").read_text(encoding="utf-8").splitlines():
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue
            kind, token = line.split("\t", 1)
            needle = token.encode("utf-8")
            if kind in ("sel", "cls"):
                # ObjC method and class names are NUL-terminated C strings in Mach-O.
                self.assertIn(
                    b"\x00" + needle + b"\x00",
                    blob,
                    f"{kind} anchor {token!r} does not exist as an exact symbol in Zalo_binary",
                )
            else:
                self.assertIn(needle, blob, f"{kind} anchor {token!r} missing in Zalo_binary")


if __name__ == "__main__":
    unittest.main()
