#!/usr/bin/env python3
"""Text-first Xcode project for Meine v2. File-system synchronized (Xcode 16+) with VLCKitSPM."""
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

pbx = f"""// !$*UTF8*$!
{{
	archiveVersion = 1;
	classes = {{
	}};
	objectVersion = 70;
	objects = {{

/* Begin PBXBuildFile section */
		{PKG_BF} /* VLCKitSPM in Frameworks */ = {{isa = PBXBuildFile; productRef = {PKG_PROD} /* VLCKitSPM */; }};
/* End PBXBuildFile section */

/* Begin PBXContainerItemProxy section */
		{TEST_PROXY} /* PBXContainerItemProxy */ = {{
			isa = PBXContainerItemProxy;
			containerPortal = {PROJECT} /* Project object */;
			proxyType = 1;
			remoteGlobalIDString = {TARGET};
			remoteInfo = Meine;
		}};
/* End PBXContainerItemProxy section */

/* Begin PBXFileSystemSynchronizedBuildFileExceptionSet section */
		{EXCEPTIONS} /* Exceptions for "Meine" folder in "Synchronize Root Group" */ = {{
			isa = PBXFileSystemSynchronizedBuildFileExceptionSet;
			membershipExceptions = (
				Info.plist,
				PrivacyInfo.xcprivacy,
			);
			target = {TARGET} /* Meine */;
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
		{TEST_PRODUCT} /* MeineTests.xctest */ = {{isa = PBXFileReference; explicitFileType = wrapper.cfbundle; includeInIndex = 0; path = MeineTests.xctest; sourceTree = BUILT_PRODUCTS_DIR; }};
/* End PBXFileReference section */

/* Begin PBXGroup section */
		{G_ROOT} = {{
			isa = PBXGroup;
			children = (
				{APP_SYNC} /* Meine */,
				{TEST_SYNC} /* MeineTests */,
				{G_PROD} /* Products */,
			);
			sourceTree = "<group>";
		}};
		{G_PROD} /* Products */ = {{
			isa = PBXGroup;
			children = (
				{PRODUCT} /* Meine.app */,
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
			);
			buildRules = (
			);
			dependencies = (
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
				{TEST_TARGET} /* MeineTests */,
			);
		}};
/* End PBXProject section */

/* Begin PBXResourcesBuildPhase section */
		{RESOURCES} /* Resources */ = {{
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
				IPHONEOS_DEPLOYMENT_TARGET = 18.0;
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
				IPHONEOS_DEPLOYMENT_TARGET = 18.0;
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
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = NO;
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOLS = NO;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				CODE_SIGN_IDENTITY = "";
				CODE_SIGN_STYLE = Manual;
				CURRENT_PROJECT_VERSION = 2;
				DEVELOPMENT_TEAM = "";
				ENABLE_PREVIEWS = NO;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = Meine/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 2.0;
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
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOL_EXTENSIONS = NO;
				ASSETCATALOG_COMPILER_GENERATE_SWIFT_ASSET_SYMBOLS = NO;
				ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;
				ASSETCATALOG_COMPILER_OPTIMIZATION = space;
				CODE_SIGNING_ALLOWED = NO;
				CODE_SIGNING_REQUIRED = NO;
				CODE_SIGN_IDENTITY = "";
				CODE_SIGN_STYLE = Manual;
				CURRENT_PROJECT_VERSION = 2;
				DEVELOPMENT_TEAM = "";
				ENABLE_PREVIEWS = NO;
				GENERATE_INFOPLIST_FILE = NO;
				INFOPLIST_FILE = Meine/Info.plist;
				LD_RUNPATH_SEARCH_PATHS = (
					"$(inherited)",
					"@executable_path/Frameworks",
				);
				MARKETING_VERSION = 2.0;
				PRODUCT_BUNDLE_IDENTIFIER = app.meine.ios;
				PRODUCT_NAME = "$(TARGET_NAME)";
				STRIP_STYLE = all;
				SUPPORTED_PLATFORMS = "iphoneos iphonesimulator";
				SUPPORTS_MACCATALYST = NO;
				SWIFT_EMIT_LOC_STRINGS = YES;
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
				IPHONEOS_DEPLOYMENT_TARGET = 18.0;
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
				IPHONEOS_DEPLOYMENT_TARGET = 18.0;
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

