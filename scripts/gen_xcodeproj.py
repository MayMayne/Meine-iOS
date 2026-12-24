#!/usr/bin/env python3
"""Text-first Xcode project for Meine v2. File-system synchronized (Xcode 16+) with VLCKitSPM & MeineWidgets.appex."""
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PROJ = ROOT / "Meine.xcodeproj"
SCHEME = PROJ / "xcshareddata" / "xcschemes"

def hid(n):
    return f"M{n:023X}"

PROJECT, TARGET, APP_SYNC, TEST_SYNC, SOURCES, RESOURCES, FRAMEWORKS = (hid(i) for i in range(1, 8))
PRODUCT, TEST_PRODUCT, G_ROOT, G_PROD = (hid(i) for i in range(8, 12))
CL_PROJ, CL_TGT, CL_TEST = hid(12), hid(13), hid(14)
CFG_PD, CFG_PR, CFG_TD, CFG_TR, CFG_TED, CFG_TER = (hid(i) for i in range(15, 21))
TEST_TARGET, TEST_DEP, TEST_PROXY, EXCEPTIONS = hid(21), hid(22), hid(23), hid(24)
TEST_SOURCES, TEST_FRAMEWORKS, TEST_RESOURCES = hid(25), hid(26), hid(27)
PKG_REF, PKG_PROD, PKG_BF = hid(28), hid(29), hid(30)

# Real iOS Home Screen WidgetKit Extension (`MeineWidgets.appex`) + Shared Bridge File
WIDGET_TARGET, WIDGET_SYNC, WIDGET_EXCEPTIONS = hid(31), hid(32), hid(33)
WIDGET_SOURCES, WIDGET_FRAMEWORKS, WIDGET_RESOURCES = hid(34), hid(35), hid(36)
WIDGET_PRODUCT, CL_WIDGET, CFG_WD, CFG_WR = hid(37), hid(38), hid(39), hid(40)
WIDGET_DEP, WIDGET_PROXY, EMBED_EXT_PHASE, EMBED_WIDGET_BF = hid(41), hid(42), hid(43), hid(44)
SHARED_BRIDGE_REF, SHARED_BRIDGE_BF_APP, SHARED_BRIDGE_BF_WIDGET = hid(45), hid(46), hid(47)
ONNX_META_REF, ONNX_META_BF = hid(48), hid(49)
ONNX_VOICES_REF, ONNX_VOICES_BF = hid(50), hid(51)
ONNX_IPA_REF, ONNX_IPA_BF = hid(52), hid(53)
ONNX_ORT_JS_REF, ONNX_ORT_JS_BF = hid(54), hid(55)
ONNX_ORT_WASM_REF, ONNX_ORT_WASM_BF = hid(56), hid(57)

# Real iOS Share Extension (`MeineShareExtension.appex`) + Shared Handoff Bridge
SHARE_TARGET, SHARE_SYNC, SHARE_EXCEPTIONS = hid(58), hid(59), hid(60)
SHARE_SOURCES, SHARE_FRAMEWORKS, SHARE_RESOURCES = hid(61), hid(62), hid(63)
SHARE_PRODUCT, CL_SHARE, CFG_SD, CFG_SR = hid(64), hid(65), hid(66), hid(67)
SHARE_DEP, SHARE_PROXY, EMBED_SHARE_BF = hid(68), hid(69), hid(70)
SHARE_BRIDGE_REF, SHARE_BRIDGE_BF_APP, SHARE_BRIDGE_BF_EXT = hid(71), hid(72), hid(73)

pbx = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 70;
	objects = {{

/* Begin PBXBuildFile section */
		{PKG_BF} /* VLCKitSPM in Frameworks */ = {{isa = PBXBuildFile; productRef = {PKG_PROD} /* VLCKitSPM */; }};
		{EMBED_WIDGET_BF} /* MeineWidgets.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {WIDGET_PRODUCT} /* MeineWidgets.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
		{EMBED_SHARE_BF} /* MeineShareExtension.appex in Embed Foundation Extensions */ = {{isa = PBXBuildFile; fileRef = {SHARE_PRODUCT} /* MeineShareExtension.appex */; settings = {{ATTRIBUTES = (RemoveHeadersOnCopy, ); }}; }};
		{SHARED_BRIDGE_BF_APP} /* MeineWidgetSharedBridge.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {SHARED_BRIDGE_REF} /* MeineWidgetSharedBridge.swift */; }};
		{SHARED_BRIDGE_BF_WIDGET} /* MeineWidgetSharedBridge.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {SHARED_BRIDGE_REF} /* MeineWidgetSharedBridge.swift */; }};
		{SHARE_BRIDGE_BF_APP} /* MeineShareHandoffBridge.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {SHARE_BRIDGE_REF} /* MeineShareHandoffBridge.swift */; }};
		{SHARE_BRIDGE_BF_EXT} /* MeineShareHandoffBridge.swift in Sources */ = {{isa = PBXBuildFile; fileRef = {SHARE_BRIDGE_REF} /* MeineShareHandoffBridge.swift */; }};
		{ONNX_META_BF} /* nano_meta.json in Resources */ = {{isa = PBXBuildFile; fileRef = {ONNX_META_REF} /* nano_meta.json */; }};
		{ONNX_VOICES_BF} /* nano_voices.json in Resources */ = {{isa = PBXBuildFile; fileRef = {ONNX_VOICES_REF} /* nano_voices.json */; }};
		{ONNX_IPA_BF} /* vi_ipa_table.json in Resources */ = {{isa = PBXBuildFile; fileRef = {ONNX_IPA_REF} /* vi_ipa_table.json */; }};
		{ONNX_ORT_JS_BF} /* ort.wasm.min.js in Resources */ = {{isa = PBXBuildFile; fileRef = {ONNX_ORT_JS_REF} /* ort.wasm.min.js */; }};
		{ONNX_ORT_WASM_BF} /* ort-wasm-simd.wasm in Resources */ = {{isa = PBXBuildFile; fileRef = {ONNX_ORT_WASM_REF} /* ort-wasm-simd.wasm */; }};
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
		{TEST_PROXY} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {PROJECT} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {TARGET};
			remoteInfo = Meine;
		}};
		{WIDGET_PROXY} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {PROJECT} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {WIDGET_TARGET};
			remoteInfo = MeineWidgets;
		}};
		{SHARE_PROXY} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {PROJECT} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {SHARE_TARGET};
			remoteInfo = MeineShareExtension;
		}};
/* End PBXContainerItemProxy section */

/* Begin PBXCopyFilesBuildPhase section */
		{EMBED_EXT_PHASE} /* Embed Foundation Extensions */ = {{
			isa = PBXCopyFilesBuildPhase;
			buildActionMask = 2147483647;
			dstPath = "";
			dstSubfolderSpec = 13;
			files = (
				{EMBED_WIDGET_BF} /* MeineWidgets.appex in Embed Foundation Extensions */,
				{EMBED_SHARE_BF} /* MeineShareExtension.appex in Embed Foundation Extensions */,
			);
			name = "Embed Foundation Extensions";
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXCopyFilesBuildPhase section */

/* Begin PBXFileSystemSynchronizedBuildFileExceptionSet section */
		{EXCEPTIONS} /* Exceptions for "Meine" folder in "Synchronize Root Group" */ = {{
			isa = PBXFileSystemSynchronizedBuildFileExceptionSet;
			membershipExceptions = (
				Info.plist,
				Meine.entitlements,
				PrivacyInfo.xcprivacy,
			);
			target = {TARGET} /* Meine */;
		}};
		{WIDGET_EXCEPTIONS} /* Exceptions for "MeineWidgets" folder in "Synchronize Root Group" */ = {{
			isa = PBXFileSystemSynchronizedBuildFileExceptionSet;
			membershipExceptions = (
				Info.plist,
				MeineWidgets.entitlements,
			);
			target = {WIDGET_TARGET} /* MeineWidgets */;
		}};
		{SHARE_EXCEPTIONS} /* Exceptions for "MeineShareExtension" folder in "Synchronize Root Group" */ = {{
			isa = PBXFileSystemSynchronizedBuildFileExceptionSet;
			membershipExceptions = (
				Info.plist,
				MeineShareExtension.entitlements,
			);
			target = {SHARE_TARGET} /* MeineShareExtension */;
		}};
/* End PBXFileSystemSynchronizedBuildFileExceptionSet section */

/* Begin PBXFileSystemSynchronizedRootGroup section */
		{APP_SYNC} /* Meine */ = {{
			isa = PBXFileSystemSynchronizedRootGroup;
			exceptions = (
				{EXCEPTIONS} /* Exceptions for "Meine" folder in "Synchronize Root Group" */,
			);
			path = Meine;
			sourceTree = "<group>";
		}};
		{WIDGET_SYNC} /* MeineWidgets */ = {{
			isa = PBXFileSystemSynchronizedRootGroup;
			exceptions = (
				{WIDGET_EXCEPTIONS} /* Exceptions for "MeineWidgets" folder in "Synchronize Root Group" */,
			);
			path = MeineWidgets;
			sourceTree = "<group>";
		}};
		{SHARE_SYNC} /* MeineShareExtension */ = {{
			isa = PBXFileSystemSynchronizedRootGroup;
			exceptions = (
				{SHARE_EXCEPTIONS} /* Exceptions for "MeineShareExtension" folder in "Synchronize Root Group" */,
			);
			path = MeineShareExtension;
			sourceTree = "<group>";
		}};
		{TEST_SYNC} /* MeineTests */ = {{
			isa = PBXFileSystemSynchronizedRootGroup;
			path = MeineTests;
			sourceTree = "<group>";
		}};
/* End PBXFileSystemSynchronizedRootGroup section */

/* Begin PBXFrameworksBuildPhase section */
		{FRAMEWORKS} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{PKG_BF} /* VLCKitSPM in Frameworks */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{WIDGET_FRAMEWORKS} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{SHARE_FRAMEWORKS} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{TEST_FRAMEWORKS} /* Frameworks */ = {{
			isa = PBXFrameworksBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXFrameworksBuildPhase section */

/* Begin PBXFileReference section */
		{PRODUCT} /* Meine.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = Meine.app; sourceTree = BUILT_PRODUCTS_DIR; }};
		{WIDGET_PRODUCT} /* MeineWidgets.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = MeineWidgets.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
		{SHARE_PRODUCT} /* MeineShareExtension.appex */ = {{isa = PBXFileReference; explicitFileType = "wrapper.app-extension"; includeInIndex = 0; path = MeineShareExtension.appex; sourceTree = BUILT_PRODUCTS_DIR; }};
		{TEST_PRODUCT} /* MeineTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = MeineTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};
		{SHARED_BRIDGE_REF} /* MeineWidgetSharedBridge.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = MeineShared/MeineWidgetSharedBridge.swift; sourceTree = "<group>"; }};
		{SHARE_BRIDGE_REF} /* MeineShareHandoffBridge.swift */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = MeineShared/MeineShareHandoffBridge.swift; sourceTree = "<group>"; }};
		{ONNX_META_REF} /* nano_meta.json */ = {{isa = PBXFileReference; lastKnownFileType = text.json; path = MeineResources/OnnxRuntime/nano_meta.json; sourceTree = "<group>"; }};
		{ONNX_VOICES_REF} /* nano_voices.json */ = {{isa = PBXFileReference; lastKnownFileType = text.json; path = MeineResources/OnnxRuntime/nano_voices.json; sourceTree = "<group>"; }};
		{ONNX_IPA_REF} /* vi_ipa_table.json */ = {{isa = PBXFileReference; lastKnownFileType = text.json; path = MeineResources/OnnxRuntime/vi_ipa_table.json; sourceTree = "<group>"; }};
		{ONNX_ORT_JS_REF} /* ort.wasm.min.js */ = {{isa = PBXFileReference; explicitFileType = text; path = MeineResources/OnnxRuntime/ort.wasm.min.js; sourceTree = "<group>"; }};
		{ONNX_ORT_WASM_REF} /* ort-wasm-simd.wasm */ = {{isa = PBXFileReference; explicitFileType = file; path = MeineResources/OnnxRuntime/ort-wasm-simd.wasm; sourceTree = "<group>"; }};
/* End PBXFileReference section */

/* Begin PBXGroup section */
		{G_ROOT} = {{
			isa = PBXGroup;
			children = (
				{APP_SYNC} /* Meine */,
				{WIDGET_SYNC} /* MeineWidgets */,
				{SHARE_SYNC} /* MeineShareExtension */,
				{SHARED_BRIDGE_REF} /* MeineWidgetSharedBridge.swift */,
				{SHARE_BRIDGE_REF} /* MeineShareHandoffBridge.swift */,
				{ONNX_META_REF} /* nano_meta.json */,
				{ONNX_VOICES_REF} /* nano_voices.json */,
				{ONNX_IPA_REF} /* vi_ipa_table.json */,
				{ONNX_ORT_JS_REF} /* ort.wasm.min.js */,
				{ONNX_ORT_WASM_REF} /* ort-wasm-simd.wasm */,
				{TEST_SYNC} /* MeineTests */,
				{G_PROD} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{G_PROD} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{PRODUCT} /* Meine.app */,
				{WIDGET_PRODUCT} /* MeineWidgets.appex */,
				{SHARE_PRODUCT} /* MeineShareExtension.appex */,
				{TEST_PRODUCT} /* MeineTests.xctest */,
			);
			name = Products;
			sourceTree = "<group>";
		}};
/* End PBXGroup section */

/* Begin PBXNativeTarget section */
		{TARGET} /* Meine */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {CL_TGT} /* Build configuration list for PBXNativeTarget "Meine" */;
			buildPhases = (
				{SOURCES} /* Sources */,
				{FRAMEWORKS} /* Frameworks */,
				{RESOURCES} /* Resources */,
				{EMBED_EXT_PHASE} /* Embed Foundation Extensions */,
			);
			buildRules = (
			);
			dependencies = (
				{WIDGET_DEP} /* PBXTargetDependency */,
				{SHARE_DEP} /* PBXTargetDependency */,
			);
			fileSystemSynchronizedGroups = (
				{APP_SYNC} /* Meine */,
			);
			name = Meine;
			packageProductDependencies = (
				{PKG_PROD} /* VLCKitSPM */,
			);
			productName = Meine;
			productReference = {PRODUCT} /* Meine.app */;
			productType = "com.apple.product-type.application";
		}};
		{WIDGET_TARGET} /* MeineWidgets */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {CL_WIDGET} /* Build configuration list for PBXNativeTarget "MeineWidgets" */;
			buildPhases = (
				{WIDGET_SOURCES} /* Sources */,
				{WIDGET_FRAMEWORKS} /* Frameworks */,
				{WIDGET_RESOURCES} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			fileSystemSynchronizedGroups = (
				{WIDGET_SYNC} /* MeineWidgets */,
			);
			name = MeineWidgets;
			packageProductDependencies = (
			);
			productName = MeineWidgets;
			productReference = {WIDGET_PRODUCT} /* MeineWidgets.appex */;
			productType = "com.apple.product-type.app-extension";
		}};
		{SHARE_TARGET} /* MeineShareExtension */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {CL_SHARE} /* Build configuration list for PBXNativeTarget "MeineShareExtension" */;
			buildPhases = (
				{SHARE_SOURCES} /* Sources */,
				{SHARE_FRAMEWORKS} /* Frameworks */,
				{SHARE_RESOURCES} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
			);
			fileSystemSynchronizedGroups = (
				{SHARE_SYNC} /* MeineShareExtension */,
			);
			name = MeineShareExtension;
			packageProductDependencies = (
			);
			productName = MeineShareExtension;
			productReference = {SHARE_PRODUCT} /* MeineShareExtension.appex */;
			productType = "com.apple.product-type.app-extension";
		}};
		{TEST_TARGET} /* MeineTests */ = {{
			isa = PBXNativeTarget;
			buildConfigurationList = {CL_TEST} /* Build configuration list for PBXNativeTarget "MeineTests" */;
			buildPhases = (
				{TEST_SOURCES} /* Sources */,
				{TEST_FRAMEWORKS} /* Frameworks */,
				{TEST_RESOURCES} /* Resources */,
			);
			buildRules = (
			);
			dependencies = (
				{TEST_DEP} /* PBXTargetDependency */,
			);
			fileSystemSynchronizedGroups = (
				{TEST_SYNC} /* MeineTests */,
			);
			name = MeineTests;
			packageProductDependencies = (
			);
			productName = MeineTests;
			productReference = {TEST_PRODUCT} /* MeineTests.xctest */;
			productType = "com.apple.product-type.bundle.unit-test";
		}};
/* End PBXNativeTarget section */

/* Begin PBXProject section */
		{PROJECT} /* Project object */ = {{
			isa = PBXProject;
			attributes = {{
				BuildIndependentTargetsInParallel = 1;
				LastSwiftUpdateCheck = 1600;
				LastUpgradeCheck = 1600;
				TargetAttributes = {{
					{TARGET} = {{
						CreatedOnToolsVersion = 16.0;
					}};
					{WIDGET_TARGET} = {{
						CreatedOnToolsVersion = 16.0;
					}};
					{SHARE_TARGET} = {{
						CreatedOnToolsVersion = 16.0;
					}};
					{TEST_TARGET} = {{
						CreatedOnToolsVersion = 16.0;
						TestTargetID = {TARGET};
					}};
				}};
			}};
			buildConfigurationList = {CL_PROJ} /* Build configuration list for PBXProject "Meine" */;
			compatibilityVersion = "Xcode 14.0";
			developmentRegion = vi;
			hasScannedForEncodings = 0;
			knownRegions = (
				en,
				Base,
				vi,
			);
			mainGroup = {G_ROOT};
			packageReferences = (
				{PKG_REF} /* XCRemoteSwiftPackageReference "vlckit-spm" */,
			);
			productRefGroup = {G_PROD} /* Products */;
			projectDirPath = "";
			projectRoot = "";
			targets = (
				{TARGET} /* Meine */,
				{WIDGET_TARGET} /* MeineWidgets */,
				{SHARE_TARGET} /* MeineShareExtension */,
				{TEST_TARGET} /* MeineTests */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{RESOURCES} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{ONNX_META_BF} /* nano_meta.json in Resources */,
				{ONNX_VOICES_BF} /* nano_voices.json in Resources */,
				{ONNX_IPA_BF} /* vi_ipa_table.json in Resources */,
				{ONNX_ORT_JS_BF} /* ort.wasm.min.js in Resources */,
				{ONNX_ORT_WASM_BF} /* ort-wasm-simd.wasm in Resources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{WIDGET_RESOURCES} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{SHARE_RESOURCES} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{TEST_RESOURCES} /* Resources */ = {{
			isa = PBXResourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXResourcesBuildPhase section */

/* Begin PBXSourcesBuildPhase section */
		{SOURCES} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{SHARED_BRIDGE_BF_APP} /* MeineWidgetSharedBridge.swift in Sources */,
				{SHARE_BRIDGE_BF_APP} /* MeineShareHandoffBridge.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{WIDGET_SOURCES} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{SHARED_BRIDGE_BF_WIDGET} /* MeineWidgetSharedBridge.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{SHARE_SOURCES} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
				{SHARE_BRIDGE_BF_EXT} /* MeineShareHandoffBridge.swift in Sources */,
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
		{TEST_SOURCES} /* Sources */ = {{
			isa = PBXSourcesBuildPhase;
			buildActionMask = 2147483647;
			files = (
			);
			runOnlyForDeploymentPostprocessing = 0;
		}};
/* End PBXSourcesBuildPhase section */

/* Begin PBXTargetDependency section */
		{TEST_DEP} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {TARGET} /* Meine */;
			targetProxy = {TEST_PROXY} /* PBXContainerItemProxy */;
		}};
		{WIDGET_DEP} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {WIDGET_TARGET} /* MeineWidgets */;
			targetProxy = {WIDGET_PROXY} /* PBXContainerItemProxy */;
		}};
		{SHARE_DEP} /* PBXTargetDependency */ = {{
			isa = PBXTargetDependency;
			target = {SHARE_TARGET} /* MeineShareExtension */;
			targetProxy = {SHARE_PROXY} /* PBXContainerItemProxy */;
		}};
/* End PBXTargetDependency section */

/* Begin XCBuildConfiguration section */
		{CFG_PD} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				COPY_PHASE_STRIP = NO;
				DEBUG_INFORMATION_FORMAT = dwarf;
				ENABLE_TESTABILITY = YES;
				ENABLE_USER_SCRIPT_SANDBOXING = NO;
				GCC_DYNAMIC_NO_PIC = NO;
				GCC_OPTIMIZATION_LEVEL = 0;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				ONLY_ACTIVE_ARCH = YES;
				SDKROOT = iphoneos;
				SWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;
				SWIFT_OPTIMIZATION_LEVEL = "-Onone";
				SWIFT_VERSION = 5.0;
			}};
			name = Debug;
		}};
		{CFG_PR} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ALWAYS_SEARCH_USER_PATHS = NO;
				CLANG_ENABLE_MODULES = YES;
				CLANG_ENABLE_OBJC_ARC = YES;
				DEAD_CODE_STRIPPING = YES;
				DEBUG_INFORMATION_FORMAT = "dwarf-with-dsym";
				DEPLOYMENT_POSTPROCESSING = YES;
				ENABLE_USER_SCRIPT_SANDBOXING = NO;
				GCC_OPTIMIZATION_LEVEL = s;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				LLVM_LTO = YES_THIN;
				SDKROOT = iphoneos;
				SEPARATE_STRIP = YES;
				STRIP_INSTALLED_PRODUCT = YES;
				STRIP_SWIFT_SYMBOLS = YES;
				SWIFT_COMPILATION_MODE = wholemodule;
				SWIFT_OPTIMIZATION_LEVEL = "-Osize";
				SWIFT_VERSION = 5.0;
				VALIDATE_PRODUCT = YES;
			}};
			name = Release;
		}};
		{CFG_TD} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "AppIconTet AppIconChristmas AppIconGoat AppIconMidnight AppIconObsidianGold AppIconSakura AppIconEmerald AppIconSunset AppIconLiquidGlass AppIconMonochrome";
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = NO;
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOLS = NO;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES;
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				CODE_SIGN_ENTITLEMENTS = Meine/Meine.entitlements;
				CODE_SIGN_IDENTITY = "";
				CODE_SIGN_STYLE = Manual;
				CURRENT_PROJECT_VERSION = 680;
				DEVELOPMENT_TEAM = "";
				ENABLE_PREVIEWS = NO;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = Meine/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 6.8.0;
				PRODUCT_BUNDLE_IDENTIFIER = app.meine.ios;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{CFG_TR} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				ASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;
				ASSETCATALOG_COMPILER_ALTERNATE_APPICON_NAMES = "AppIconTet AppIconChristmas AppIconGoat AppIconMidnight AppIconObsidianGold AppIconSakura AppIconEmerald AppIconSunset AppIconLiquidGlass AppIconMonochrome";
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = NO;
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOLS = NO;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				ASSETCATALOG_COMPILER_INCLUDE_ALL_APPICON_ASSETS = YES;
				ASSETCATALOG_COMPILER_OPTIMIZATION = space;
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				CODE_SIGN_ENTITLEMENTS = Meine/Meine.entitlements;
				CODE_SIGN_IDENTITY = "";
				CODE_SIGN_STYLE = Manual;
				CURRENT_PROJECT_VERSION = 680;
				DEAD_CODE_STRIPPING = YES;
				DEPLOYMENT_POSTPROCESSING = NO;
				DEVELOPMENT_TEAM = "";
				ENABLE_PREVIEWS = NO;
				ENABLE_TESTABILITY = NO;
				GCC_SYMBOLS_PRIVATE_EXTERN = YES;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = Meine/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				LLVM_LTO = NO;
				MARKETING_VERSION = 6.8.0;
				PRODUCT_BUNDLE_IDENTIFIER = app.meine.ios;
				PRODUCT_NAME = "$(TARGET_NAME)";
				STRIP_INSTALLED_PRODUCT = NO;
				STRIP_STYLE = "non-global";
				STRIP_SWIFT_SYMBOLS = YES;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_REFLECTION_METADATA_LEVEL = "without-names";
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
		{CFG_WD} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				APPLICATION_EXTENSION_API_ONLY = YES;
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				CODE_SIGN_ENTITLEMENTS = MeineWidgets/MeineWidgets.entitlements;
				CODE_SIGN_IDENTITY = "";
				CODE_SIGN_STYLE = Manual;
				CURRENT_PROJECT_VERSION = 680;
				DEVELOPMENT_TEAM = "";
				ENABLE_PREVIEWS = NO;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = MeineWidgets/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@executable_path/../../Frameworks",
				);
				MARKETING_VERSION = 6.8.0;
				PRODUCT_BUNDLE_IDENTIFIER = app.meine.ios.widgets;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SKIP_INSTALL = YES;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{CFG_WR} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				APPLICATION_EXTENSION_API_ONLY = YES;
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				CODE_SIGN_ENTITLEMENTS = MeineWidgets/MeineWidgets.entitlements;
				CODE_SIGN_IDENTITY = "";
				CODE_SIGN_STYLE = Manual;
				CURRENT_PROJECT_VERSION = 680;
				DEAD_CODE_STRIPPING = YES;
				DEPLOYMENT_POSTPROCESSING = NO;
				DEVELOPMENT_TEAM = "";
				ENABLE_PREVIEWS = NO;
				ENABLE_TESTABILITY = NO;
				GCC_SYMBOLS_PRIVATE_EXTERN = YES;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = MeineWidgets/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@executable_path/../../Frameworks",
				);
				LLVM_LTO = NO;
				MARKETING_VERSION = 6.8.0;
				PRODUCT_BUNDLE_IDENTIFIER = app.meine.ios.widgets;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SKIP_INSTALL = YES;
				STRIP_INSTALLED_PRODUCT = NO;
				STRIP_STYLE = "non-global";
				STRIP_SWIFT_SYMBOLS = YES;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_REFLECTION_METADATA_LEVEL = "without-names";
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
		{CFG_SD} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				APPLICATION_EXTENSION_API_ONLY = YES;
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				CODE_SIGN_ENTITLEMENTS = MeineShareExtension/MeineShareExtension.entitlements;
				CODE_SIGN_IDENTITY = "";
				CODE_SIGN_STYLE = Manual;
				CURRENT_PROJECT_VERSION = 680;
				DEVELOPMENT_TEAM = "";
				ENABLE_PREVIEWS = NO;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = MeineShareExtension/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@executable_path/../../Frameworks",
				);
				MARKETING_VERSION = 6.8.0;
				PRODUCT_BUNDLE_IDENTIFIER = app.meine.ios.share;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SKIP_INSTALL = YES;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Debug;
		}};
		{CFG_SR} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				APPLICATION_EXTENSION_API_ONLY = YES;
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				CODE_SIGN_ENTITLEMENTS = MeineShareExtension/MeineShareExtension.entitlements;
				CODE_SIGN_IDENTITY = "";
				CODE_SIGN_STYLE = Manual;
				CURRENT_PROJECT_VERSION = 680;
				DEAD_CODE_STRIPPING = YES;
				DEPLOYMENT_POSTPROCESSING = NO;
				DEVELOPMENT_TEAM = "";
				ENABLE_PREVIEWS = NO;
				ENABLE_TESTABILITY = NO;
				GCC_SYMBOLS_PRIVATE_EXTERN = YES;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = MeineShareExtension/Info.plist;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@executable_path/../../Frameworks",
				);
				LLVM_LTO = NO;
				MARKETING_VERSION = 6.8.0;
				PRODUCT_BUNDLE_IDENTIFIER = app.meine.ios.share;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SKIP_INSTALL = YES;
				STRIP_INSTALLED_PRODUCT = NO;
				STRIP_STYLE = "non-global";
				STRIP_SWIFT_SYMBOLS = YES;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
				SWIFT_REFLECTION_METADATA_LEVEL = "without-names";
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
			}};
			name = Release;
		}};
		{CFG_TED} /* Debug */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				BUNDLE_LOADER = "$(TEST_HOST)";
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				CODE_SIGN_STYLE = Manual;
				DEVELOPMENT_TEAM = "";
				GENERATE_INFOPLIST_FILE = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@loader_path/Frameworks",
				);
				PRODUCT_BUNDLE_IDENTIFIER = app.meine.ios.tests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SDKROOT = iphoneos;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/Meine.app/Meine";
			}};
			name = Debug;
		}};
		{CFG_TER} /* Release */ = {{
			isa = XCBuildConfiguration;
			buildSettings = {{
				BUNDLE_LOADER = "$(TEST_HOST)";
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				CODE_SIGN_STYLE = Manual;
				DEVELOPMENT_TEAM = "";
				GENERATE_INFOPLIST_FILE = YES;
				IPHONEOS_DEPLOYMENT_TARGET = 15.0;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
					"@loader_path/Frameworks",
				);
				PRODUCT_BUNDLE_IDENTIFIER = app.meine.ios.tests;
				PRODUCT_NAME = "$(TARGET_NAME)";
				SDKROOT = iphoneos;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SWIFT_VERSION = 5.0;
				TARGETED_DEVICE_FAMILY = "1,2";
				TEST_HOST = "$(BUILT_PRODUCTS_DIR)/Meine.app/Meine";
			}};
			name = Release;
		}};
/* End XCBuildConfiguration section */

/* Begin XCConfigurationList section */
		{CL_PROJ} /* Build configuration list for PBXProject "Meine" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{CFG_PD} /* Debug */,
				{CFG_PR} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{CL_TGT} /* Build configuration list for PBXNativeTarget "Meine" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{CFG_TD} /* Debug */,
				{CFG_TR} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{CL_WIDGET} /* Build configuration list for PBXNativeTarget "MeineWidgets" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{CFG_WD} /* Debug */,
				{CFG_WR} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{CL_SHARE} /* Build configuration list for PBXNativeTarget "MeineShareExtension" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{CFG_SD} /* Debug */,
				{CFG_SR} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
		{CL_TEST} /* Build configuration list for PBXNativeTarget "MeineTests" */ = {{
			isa = XCConfigurationList;
			buildConfigurations = (
				{CFG_TED} /* Debug */,
				{CFG_TER} /* Release */,
			);
			defaultConfigurationIsVisible = 0;
			defaultConfigurationName = Release;
		}};
/* End XCConfigurationList section */

/* Begin XCRemoteSwiftPackageReference section */
		{PKG_REF} /* XCRemoteSwiftPackageReference "vlckit-spm" */ = {{
			isa = XCRemoteSwiftPackageReference;
			repositoryURL = "https://github.com/virtualox/vlckit-spm";
			requirement = {{
				kind = exactVersion;
				version = "4.0.0-alpha.21";
			}};
		}};
/* End XCRemoteSwiftPackageReference section */

/* Begin XCSwiftPackageProductDependency section */
		{PKG_PROD} /* VLCKitSPM */ = {{
			isa = XCSwiftPackageProductDependency;
			package = {PKG_REF} /* XCRemoteSwiftPackageReference "vlckit-spm" */;
			productName = VLCKitSPM;
		}};
/* End XCSwiftPackageProductDependency section */
	}};
	rootObject = {PROJECT} /* Project object */;
}}
"""

PROJ.mkdir(parents=True, exist_ok=True)
(PROJ / "project.pbxproj").write_text(pbx)
SCHEME.mkdir(parents=True, exist_ok=True)
(SCHEME / "Meine.xcscheme").write_text(f"""<?xml version="1.0" encoding="UTF-8"?>
<Scheme
   LastUpgradeVersion = "1600"
   version = "1.7">
   <BuildAction
      parallelizeBuildables = "YES"
      buildImplicitDependencies = "YES">
      <BuildActionEntries>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{WIDGET_TARGET}"
               BuildableName = "MeineWidgets.appex"
               BlueprintName = "MeineWidgets"
               ReferencedContainer = "container:Meine.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{SHARE_TARGET}"
               BuildableName = "MeineShareExtension.appex"
               BlueprintName = "MeineShareExtension"
               ReferencedContainer = "container:Meine.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
         <BuildActionEntry
            buildForTesting = "YES"
            buildForRunning = "YES"
            buildForProfiling = "YES"
            buildForArchiving = "YES"
            buildForAnalyzing = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{TARGET}"
               BuildableName = "Meine.app"
               BlueprintName = "Meine"
               ReferencedContainer = "container:Meine.xcodeproj">
            </BuildableReference>
         </BuildActionEntry>
      </BuildActionEntries>
   </BuildAction>
   <TestAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      shouldUseLaunchSchemeArgsEnv = "YES">
      <Testables>
         <TestableReference
            skipped = "NO"
            parallelizable = "YES">
            <BuildableReference
               BuildableIdentifier = "primary"
               BlueprintIdentifier = "{TEST_TARGET}"
               BuildableName = "MeineTests.xctest"
               BlueprintName = "MeineTests"
               ReferencedContainer = "container:Meine.xcodeproj">
            </BuildableReference>
         </TestableReference>
      </Testables>
   </TestAction>
   <LaunchAction
      buildConfiguration = "Debug"
      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"
      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"
      launchStyle = "0"
      useCustomWorkingDirectory = "NO"
      ignoresPersistentStateOnLaunch = "NO"
      debugDocumentVersioning = "YES"
      debugServiceExtension = "internal"
      allowLocationSimulation = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{TARGET}"
            BuildableName = "Meine.app"
            BlueprintName = "Meine"
            ReferencedContainer = "container:Meine.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </LaunchAction>
   <ProfileAction
      buildConfiguration = "Release"
      shouldUseLaunchSchemeArgsEnv = "YES"
      savedToolIdentifier = ""
      useCustomWorkingDirectory = "NO"
      debugDocumentVersioning = "YES">
      <BuildableProductRunnable
         runnableDebuggingMode = "0">
         <BuildableReference
            BuildableIdentifier = "primary"
            BlueprintIdentifier = "{TARGET}"
            BuildableName = "Meine.app"
            BlueprintName = "Meine"
            ReferencedContainer = "container:Meine.xcodeproj">
         </BuildableReference>
      </BuildableProductRunnable>
   </ProfileAction>
   <AnalyzeAction
      buildConfiguration = "Debug">
   </AnalyzeAction>
   <ArchiveAction
      buildConfiguration = "Release"
      revealArchiveInOrganizer = "YES">
   </ArchiveAction>
</Scheme>
""")
print("wrote", PROJ / "project.pbxproj")
print("TARGET", TARGET)
print("WIDGET", WIDGET_TARGET)
print("TEST", TEST_TARGET)
print("VLCKIT_PKG", PKG_REF)

# Sync bundled comic & reader fonts (Meine/Fonts/*.ttf, *.otf) into Info.plist UIAppFonts
import plistlib
fonts_dir = ROOT / "Meine" / "Fonts"
info_plist_path = ROOT / "Meine" / "Info.plist"
if fonts_dir.is_dir() and info_plist_path.is_file():
    font_files = sorted(
        p.name for p in fonts_dir.iterdir()
        if p.is_file() and p.suffix.lower() in (".ttf", ".otf")
    )
    if len(font_files) != len(set(f.lower() for f in font_files)):
        raise SystemExit("Duplicate font basenames detected in Meine/Fonts/")
    with info_plist_path.open("rb") as fp:
        plist_data = plistlib.load(fp)
    if font_files:
        plist_data["UIAppFonts"] = font_files
        with info_plist_path.open("wb") as fp:
            plistlib.dump(plist_data, fp, sort_keys=False)
        print(f"synced {len(font_files)} bundled fonts into Meine/Info.plist UIAppFonts")
