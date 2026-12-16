#!/usr/bin/env python3
"""Generate ios/AETHER-iOS.xcodeproj/project.pbxproj from the file tree.
Deterministic UUIDs (hash of relative path) so re-runs are stable.
Run: python3 ios/scripts/generate-xcodeproj.py
"""
import hashlib, os, sys

ROOT = os.path.join(os.path.dirname(__file__), "..")
PROJ = os.path.join(ROOT, "AETHER-iOS.xcodeproj")


def marketing_version(default: str = "3.1.0") -> str:
    """The version the project already ships. Regenerating the project must not
    quietly set the app back to an old version — the release tag's version wins."""
    path = os.path.join(PROJ, "project.pbxproj")
    try:
        with open(path) as f:
            for line in f:
                line = line.strip()
                if line.startswith("MARKETING_VERSION = "):
                    return line.split("=", 1)[1].strip().rstrip(";")
    except OSError:
        pass
    return default

def uuid_for(key: str) -> str:
    return hashlib.sha1(key.encode()).hexdigest()[:24].upper()

def collect():
    swift, resources = [], []
    for dirpath, _, files in os.walk(os.path.join(ROOT, "Sources")):
        # Assets.xcassets is a single folder reference in Xcode, not per-file.
        if "Assets.xcassets" in dirpath:
            continue
        for f in sorted(files):
            full = os.path.join(dirpath, f)
            rel = os.path.relpath(full, ROOT)
            if rel == "Sources/AETHER/Resources/Assets.xcassets":
                continue  # added once below as a folder reference
            if f.endswith(".swift"):
                swift.append(rel)
            elif rel.startswith("Sources/AETHER/"):
                # Resources of the AETHERCore package (its asset bundle) are packed by SwiftPM /
                # the sync'd package, not copied loose into the app.
                resources.append(rel)
    # Add the asset catalog as one folder reference.
    assets = os.path.join(ROOT, "Sources/AETHER/Resources/Assets.xcassets")
    if os.path.isdir(assets):
        resources.append("Sources/AETHER/Resources/Assets.xcassets")
    return sorted(swift), sorted(resources)

def main():
    swift, resources = collect()
    print(f"Swift files: {len(swift)}")
    for s in swift: print("  ", s)
    print(f"Resource files: {len(resources)}")
    for r in resources: print("  ", r)

    # IDs
    proj_id = uuid_for("project:AETHER-iOS")
    target_id = uuid_for("target:AETHER-iOS")
    group_main = uuid_for("group:main")
    group_sources = uuid_for("group:Sources")
    group_core = uuid_for("group:AETHERCore")
    group_app = uuid_for("group:AETHER")
    group_res = uuid_for("group:Resources")
    group_products = uuid_for("group:Products")
    build_sources = uuid_for("phase:Sources")
    build_frameworks = uuid_for("phase:Frameworks")
    build_resources = uuid_for("phase:Resources")
    config_debug_proj = uuid_for("config:proj:Debug")
    config_release_proj = uuid_for("config:proj:Release")
    config_debug_target = uuid_for("config:target:Debug")
    config_release_target = uuid_for("config:target:Release")
    config_list_proj = uuid_for("configlist:project")
    config_list_target = uuid_for("configlist:target")
    product_ref = uuid_for("product:AETHER-iOS.app")

    file_refs = {}   # rel -> id
    build_files = {} # rel -> id
    for rel in swift + resources:
        file_refs[rel] = uuid_for(f"file:{rel}")
        build_files[rel] = uuid_for(f"build:{rel}")

    def fileref(rel):
        name = os.path.basename(rel)
        return f'\t\t{file_refs[rel]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = sourcecode.swift; path = {name}; sourceTree = "<group>"; }};'
    def resref(rel):
        name = os.path.basename(rel)
        # Assets.xcassets is a folder reference
        if name.endswith(".xcassets"):
            return f'\t\t{file_refs[rel]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = folder.assetcatalog; path = {name}; sourceTree = "<group>"; }};'
        if name.endswith(".ttf"):
            return f'\t\t{file_refs[rel]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = file; path = {name}; sourceTree = "<group>"; }};'
        if name.endswith(".plist"):
            return f'\t\t{file_refs[rel]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = text.plist.xml; path = {name}; sourceTree = "<group>"; }};'
        if name.endswith(".storyboard"):
            return f'\t\t{file_refs[rel]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = file.storyboard; path = {name}; sourceTree = "<group>"; }};'
        if name.endswith(".xcprivacy"):
            return f'\t\t{file_refs[rel]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = text.xml; path = {name}; sourceTree = "<group>"; }};'
        return f'\t\t{file_refs[rel]} /* {name} */ = {{isa = PBXFileReference; lastKnownFileType = file; path = {name}; sourceTree = "<group>"; }};'

    # Group children by folder
    from collections import defaultdict
    by_dir = defaultdict(list)
    for rel in swift + resources:
        by_dir[os.path.dirname(rel)].append(rel)

    lines = []
    VERSION = marketing_version()
    lines.append("// !$*UTF8*$!")
    lines.append("{")
    lines.append("\tarchiveVersion = 1;")
    lines.append("\tclasses = {")
    lines.append("\t};")
    lines.append("\tobjectVersion = 56;")
    lines.append("\tobjects = {")
    lines.append("")
    lines.append("/* Begin PBXBuildFile section */")
    for rel in swift:
        lines.append(f'\t\t{build_files[rel]} /* {os.path.basename(rel)} in Sources */ = {{isa = PBXBuildFile; fileRef = {file_refs[rel]} /* {os.path.basename(rel)} */; }};')
    for rel in resources:
        if rel.endswith("Info.plist"):
            continue  # Info.plist is referenced by build setting, not copied
        lines.append(f'\t\t{build_files[rel]} /* {os.path.basename(rel)} in Resources */ = {{isa = PBXBuildFile; fileRef = {file_refs[rel]} /* {os.path.basename(rel)} */; }};')
    lines.append("/* End PBXBuildFile section */")
    lines.append("")
    lines.append("/* Begin PBXFileReference section */")
    lines.append(f'\t\t{product_ref} /* AETHER-iOS.app */ = {{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = "AETHER-iOS.app"; sourceTree = BUILT_PRODUCTS_DIR; }};')
    for rel in swift:
        lines.append(fileref(rel))
    for rel in resources:
        lines.append(resref(rel))
    lines.append("/* End PBXFileReference section */")
    lines.append("")
    lines.append("/* Begin PBXFrameworksBuildPhase section */")
    lines.append(f'\t\t{build_frameworks} /* Frameworks */ = {{')
    lines.append("\t\t\tisa = PBXFrameworksBuildPhase;")
    lines.append("\t\t\tbuildActionMask = 2147483647;")
    lines.append("\t\t\tfiles = (")
    lines.append("\t\t\t);")
    lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    lines.append("\t\t};")
    lines.append("/* End PBXFrameworksBuildPhase section */")
    lines.append("")
    lines.append("/* Begin PBXGroup section */")
    # Main group
    lines.append(f'\t\t{group_main} /* AETHER-iOS */ = {{')
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    lines.append(f'\t\t\t\t{group_sources} /* Sources */,')
    lines.append(f'\t\t\t\t{group_products} /* Products */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")
    # Sources group
    lines.append(f'\t\t{group_sources} /* Sources */ = {{')
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    lines.append(f'\t\t\t\t{group_core} /* AETHERCore */,')
    lines.append(f'\t\t\t\t{group_app} /* AETHER */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\tpath = Sources;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")
    # Core group
    lines.append(f'\t\t{group_core} /* AETHERCore */ = {{')
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    for rel in by_dir.get("Sources/AETHERCore", []):
        if rel.startswith("Sources/AETHERCore/Resources/"):
            continue
        lines.append(f'\t\t\t\t{file_refs[rel]} /* {os.path.basename(rel)} */,')
    if any(rel.startswith("Sources/AETHERCore/Resources/") for rel in file_refs):
        lines.append(f'\t\t\t\t{uuid_for("group:AETHERCoreResources")} /* Resources */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\tpath = AETHERCore;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")
    if any(rel.startswith("Sources/AETHERCore/Resources/") for rel in file_refs):
        lines.append(f'\t\t{uuid_for("group:AETHERCoreResources")} /* Resources */ = {{')
        lines.append("\t\t\tisa = PBXGroup;")
        lines.append("\t\t\tchildren = (")
        for rel in by_dir.get("Sources/AETHERCore/Resources", []):
            lines.append(f'\t\t\t\t{file_refs[rel]} /* {os.path.basename(rel)} */,')
        lines.append("\t\t\t);")
        lines.append("\t\t\tpath = Resources;")
        lines.append("\t\t\tsourceTree = \"<group>\";")
        lines.append("\t\t};")
    # App group (flat + subgroups simplified: list all AETHER files, Resources folder)
    lines.append(f'\t\t{group_app} /* AETHER */ = {{')
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    for rel in by_dir.get("Sources/AETHER", []):
        lines.append(f'\t\t\t\t{file_refs[rel]} /* {os.path.basename(rel)} */,')
    lines.append(f'\t\t\t\t{group_res} /* Resources */,')
    # DesignSystem / Views / Player as subgroups
    for sub, gid in [("DesignSystem", uuid_for("group:DesignSystem")),
                     ("Views", uuid_for("group:Views")),
                     ("Player", uuid_for("group:Player")),
                     ("Services", uuid_for("group:Services"))]:
        lines.append(f'\t\t\t\t{gid} /* {sub} */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\tpath = AETHER;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")
    for sub in ["DesignSystem", "Views", "Player", "Services"]:
        gid = uuid_for(f"group:{sub}")
        lines.append(f'\t\t{gid} /* {sub} */ = {{')
        lines.append("\t\t\tisa = PBXGroup;")
        lines.append("\t\t\tchildren = (")
        for rel in by_dir.get(f"Sources/AETHER/{sub}", []):
            lines.append(f'\t\t\t\t{file_refs[rel]} /* {os.path.basename(rel)} */,')
        lines.append("\t\t\t);")
        lines.append(f"\t\t\tpath = {sub};")
        lines.append("\t\t\tsourceTree = \"<group>\";")
        lines.append("\t\t};")
    # Resources group
    lines.append(f'\t\t{group_res} /* Resources */ = {{')
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    for rel in by_dir.get("Sources/AETHER/Resources", []):
        lines.append(f'\t\t\t\t{file_refs[rel]} /* {os.path.basename(rel)} */,')
    lines.append(f'\t\t\t\t{uuid_for("group:Fonts")} /* Fonts */,')
    if "Sources/AETHER/Resources/Assets.xcassets" in file_refs:
        lines.append(f'\t\t\t\t{file_refs["Sources/AETHER/Resources/Assets.xcassets"]} /* Assets.xcassets */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\tpath = Resources;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")
    lines.append(f'\t\t{uuid_for("group:Fonts")} /* Fonts */ = {{')
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    for rel in by_dir.get("Sources/AETHER/Resources/Fonts", []):
        lines.append(f'\t\t\t\t{file_refs[rel]} /* {os.path.basename(rel)} */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\tpath = Fonts;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")
    # Assets.xcassets is a single PBXFileReference (folder), listed under Resources.
    pass  # handled as a file reference in Resources group
    # Products
    lines.append(f'\t\t{group_products} /* Products */ = {{')
    lines.append("\t\t\tisa = PBXGroup;")
    lines.append("\t\t\tchildren = (")
    lines.append(f'\t\t\t\t{product_ref} /* AETHER-iOS.app */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\tname = Products;")
    lines.append("\t\t\tsourceTree = \"<group>\";")
    lines.append("\t\t};")
    lines.append("/* End PBXGroup section */")
    lines.append("")
    lines.append("/* Begin PBXNativeTarget section */")
    lines.append(f'\t\t{target_id} /* AETHER-iOS */ = {{')
    lines.append("\t\t\tisa = PBXNativeTarget;")
    lines.append("\t\t\tbuildConfigurationList = " + config_list_target + " /* Build configuration list for PBXNativeTarget \"AETHER-iOS\" */;")
    lines.append("\t\t\tbuildPhases = (")
    lines.append(f'\t\t\t\t{build_sources} /* Sources */,')
    lines.append(f'\t\t\t\t{build_frameworks} /* Frameworks */,')
    lines.append(f'\t\t\t\t{build_resources} /* Resources */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\tbuildRules = (")
    lines.append("\t\t\t);")
    lines.append("\t\t\tdependencies = (")
    lines.append("\t\t\t);")
    lines.append("\t\t\tname = \"AETHER-iOS\";")
    lines.append("\t\t\tproductName = \"AETHER-iOS\";")
    lines.append("\t\t\tproductReference = " + product_ref + " /* AETHER-iOS.app */;")
    lines.append("\t\t\tproductType = \"com.apple.product-type.application\";")
    lines.append("\t\t};")
    lines.append("/* End PBXNativeTarget section */")
    lines.append("")
    lines.append("/* Begin PBXProject section */")
    lines.append(f'\t\t{proj_id} /* Project object */ = {{')
    lines.append("\t\t\tisa = PBXProject;")
    lines.append("\t\t\tattributes = {")
    lines.append("\t\t\t\tBuildIndependentTargetsInParallel = 1;")
    lines.append("\t\t\tLastSwiftUpdateCheck = 1500;")
    lines.append("\t\t\tLastUpgradeCheck = 1500;")
    lines.append("\t\t\tTargetAttributes = {")
    lines.append(f'\t\t\t\t\t{target_id} = {{')
    lines.append("\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;")
    lines.append("\t\t\t\t\t};")
    lines.append("\t\t\t};")
    lines.append("\t\t\t};")
    lines.append("\t\t\tbuildConfigurationList = " + config_list_proj + " /* Build configuration list for PBXProject \"AETHER-iOS\" */;")
    lines.append("\t\t\tcompatibilityVersion = \"Xcode 14.0\";")
    lines.append("\t\t\tdevelopmentRegion = en;")
    lines.append("\t\t\thasScannedForEncodings = 0;")
    lines.append("\t\t\tknownRegions = (")
    lines.append("\t\t\t\ten,")
    lines.append("\t\t\t\tBase,")
    lines.append("\t\t\t);")
    lines.append("\t\t\tmainGroup = " + group_main + " /* AETHER-iOS */;")
    lines.append("\t\t\tproductRefGroup = " + group_products + " /* Products */;")
    lines.append("\t\t\tprojectDirPath = \"\";")
    lines.append("\t\t\tprojectRoot = \"\";")
    lines.append("\t\t\ttargets = (")
    lines.append(f'\t\t\t\t{target_id} /* AETHER-iOS */,')
    lines.append("\t\t\t);")
    lines.append("\t\t};")
    lines.append("/* End PBXProject section */")
    lines.append("")
    lines.append("/* Begin PBXResourcesBuildPhase section */")
    lines.append(f'\t\t{build_resources} /* Resources */ = {{')
    lines.append("\t\t\tisa = PBXResourcesBuildPhase;")
    lines.append("\t\t\tbuildActionMask = 2147483647;")
    lines.append("\t\t\tfiles = (")
    for rel in resources:
        if rel.endswith("Info.plist"):
            continue
        lines.append(f'\t\t\t\t{build_files[rel]} /* {os.path.basename(rel)} in Resources */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    lines.append("\t\t};")
    lines.append("/* End PBXResourcesBuildPhase section */")
    lines.append("")
    lines.append("/* Begin PBXSourcesBuildPhase section */")
    lines.append(f'\t\t{build_sources} /* Sources */ = {{')
    lines.append("\t\t\tisa = PBXSourcesBuildPhase;")
    lines.append("\t\t\tbuildActionMask = 2147483647;")
    lines.append("\t\t\tfiles = (")
    for rel in swift:
        lines.append(f'\t\t\t\t{build_files[rel]} /* {os.path.basename(rel)} in Sources */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\trunOnlyForDeploymentPostprocessing = 0;")
    lines.append("\t\t};")
    lines.append("/* End PBXSourcesBuildPhase section */")
    lines.append("")
    lines.append("/* Begin XCBuildConfiguration section */")
    def proj_config(cid, name, extra):
        lines.append(f'\t\t{cid} /* {name} */ = {{')
        lines.append("\t\t\tisa = XCBuildConfiguration;")
        lines.append("\t\t\tbuildSettings = {")
        lines.append("\t\t\t\tALWAYS_SEARCH_USER_PATHS = NO;")
        lines.append("\t\t\t\tCLANG_ANALYZER_NONNULL = YES;")
        lines.append("\t\t\t\tCLANG_ANALYZER_NUMBER_OBJECT_CONVERSION = YES_AGGRESSIVE;")
        lines.append("\t\t\t\tCLANG_CXX_LANGUAGE_STANDARD = \"gnu++20\";")
        lines.append("\t\t\t\tCLANG_ENABLE_MODULES = YES;")
        lines.append("\t\t\t\tCLANG_ENABLE_OBJC_ARC = YES;")
        lines.append("\t\t\t\tCLANG_ENABLE_OBJC_WEAK = YES;")
        lines.append("\t\t\t\tCLANG_WARN_BLOCK_CAPTURE_AUTORELEASING = YES;")
        lines.append("\t\t\t\tCLANG_WARN_BOOL_CONVERSION = YES;")
        lines.append("\t\t\t\tCLANG_WARN_COMMA = YES;")
        lines.append("\t\t\t\tCLANG_WARN_CONSTANT_CONVERSION = YES;")
        lines.append("\t\t\t\tCLANG_WARN_DEPRECATED_OBJC_IMPLEMENTATIONS = YES;")
        lines.append("\t\t\t\tCLANG_WARN_DIRECT_OBJC_ISA_USAGE = YES_ERROR;")
        lines.append("\t\t\t\tCLANG_WARN_DOCUMENTATION_COMMENTS = YES;")
        lines.append("\t\t\t\tCLANG_WARN_EMPTY_BODY = YES;")
        lines.append("\t\t\t\tCLANG_WARN_ENUM_CONVERSION = YES;")
        lines.append("\t\t\t\tCLANG_WARN_INFINITE_RECURSION = YES;")
        lines.append("\t\t\t\tCLANG_WARN_INT_CONVERSION = YES;")
        lines.append("\t\t\t\tCLANG_WARN_NON_LITERAL_NULL_CONVERSION = YES;")
        lines.append("\t\t\t\tCLANG_WARN_OBJC_IMPLICIT_RETAIN_SELF = YES;")
        lines.append("\t\t\t\tCLANG_WARN_OBJC_LITERAL_CONVERSION = YES;")
        lines.append("\t\t\t\tCLANG_WARN_OBJC_ROOT_CLASS = YES_ERROR;")
        lines.append("\t\t\t\tCLANG_WARN_QUOTED_INCLUDE_IN_FRAMEWORK_HEADER = YES;")
        lines.append("\t\t\t\tCLANG_WARN_RANGE_LOOP_ANALYSIS = YES;")
        lines.append("\t\t\t\tCLANG_WARN_STRICT_PROTOTYPES = YES;")
        lines.append("\t\t\t\tCLANG_WARN_SUSPICIOUS_MOVE = YES;")
        lines.append("\t\t\t\tCLANG_WARN_UNGUARDED_AVAILABILITY = YES_AGGRESSIVE;")
        lines.append("\t\t\t\tCLANG_WARN_UNREACHABLE_CODE = YES;")
        lines.append("\t\t\t\tCLANG_WARN__DUPLICATE_METHOD_MATCH = YES;")
        lines.append("\t\t\t\tCOPY_PHASE_STRIP = NO;")
        lines.append("\t\t\t\tDEBUG_INFORMATION_FORMAT = \"dwarf\";")
        lines.append("\t\t\t\tENABLE_STRICT_OBJC_MSGSEND = YES;")
        lines.append("\t\t\t\tENABLE_TESTABILITY = YES;")
        lines.append("\t\t\t\tGCC_C_LANGUAGE_STANDARD = gnu17;")
        lines.append("\t\t\t\tGCC_DYNAMIC_NO_PIC = NO;")
        lines.append("\t\t\t\tGCC_NO_COMMON_BLOCKS = YES;")
        lines.append("\t\t\t\tGCC_OPTIMIZATION_LEVEL = 0;")
        lines.append("\t\t\t\tGCC_PREPROCESSOR_DEFINITIONS = (")
        lines.append("\t\t\t\t\t\"DEBUG=1\",")
        lines.append("\t\t\t\t\t\"$(inherited)\",")
        lines.append("\t\t\t\t);")
        lines.append("\t\t\t\tGCC_WARN_64_TO_32_BIT_CONVERSION = YES;")
        lines.append("\t\t\t\tGCC_WARN_ABOUT_RETURN_TYPE = YES_ERROR;")
        lines.append("\t\t\t\tGCC_WARN_UNDECLARED_SELECTOR = YES;")
        lines.append("\t\t\t\tGCC_WARN_UNINITIALIZED_AUTOS = YES_AGGRESSIVE;")
        lines.append("\t\t\t\tGCC_WARN_UNUSED_FUNCTION = YES;")
        lines.append("\t\t\t\tGCC_WARN_UNUSED_VARIABLE = YES;")
        lines.append("\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;")
        lines.append("\t\t\t\tLOCALIZATION_PREFERS_STRING_CATALOGS = YES;")
        lines.append("\t\t\t\tMTL_ENABLE_DEBUG_INFO = INCLUDE_SOURCE;")
        lines.append("\t\t\t\tMTL_FAST_MATH = YES;")
        lines.append("\t\t\t\tONLY_ACTIVE_ARCH = YES;")
        lines.append("\t\t\t\tSDKROOT = iphoneos;")
        lines.append("\t\t\t\tSWIFT_ACTIVE_COMPILATION_CONDITIONS = DEBUG;")
        lines.append("\t\t\t\tSWIFT_OPTIMIZATION_LEVEL = \"-Onone\";")
        for k, v in extra.items():
            lines.append(f"\t\t\t\t{k} = {v};")
        lines.append("\t\t\t};")
        lines.append(f"\t\t\tname = {name};")
        lines.append("\t\t};")
    proj_config(config_debug_proj, "Debug", {})
    proj_config(config_release_proj, "Release", {"DEBUG_INFORMATION_FORMAT": '"dwarf-with-dsym"', "GCC_OPTIMIZATION_LEVEL": "s", "MTL_ENABLE_DEBUG_INFO": "NO", "SWIFT_COMPILATION_MODE": "wholemodule", "SWIFT_OPTIMIZATION_LEVEL": '"-O"'})
    def target_config(cid, name, extra):
        lines.append(f'\t\t{cid} /* {name} */ = {{')
        lines.append("\t\t\tisa = XCBuildConfiguration;")
        lines.append("\t\t\tbuildSettings = {")
        lines.append("\t\t\t\tASSETCATALOG_COMPILER_APPICON_NAME = AppIcon;")
        lines.append("\t\t\t\tASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME = AccentColor;")
        lines.append("\t\t\t\tCODE_SIGN_STYLE = Automatic;")
        lines.append("\t\t\t\tCURRENT_PROJECT_VERSION = 1;")
        lines.append("\t\t\t\tGENERATE_INFOPLIST_FILE = NO;")
        lines.append("\t\t\t\tINFOPLIST_FILE = \"Sources/AETHER/Resources/Info.plist\";")
        lines.append("\t\t\t\tINFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents = YES;")
        lines.append("\t\t\t\tINFOPLIST_KEY_UILaunchStoryboardName = LaunchScreen;")
        lines.append("\t\t\t\tINFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone = \"UIInterfaceOrientationPortrait\";")
        lines.append("\t\t\t\tINFOPLIST_KEY_UISupportedInterfaceOrientations_iPad = \"UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight\";")
        lines.append("\t\t\t\tIPHONEOS_DEPLOYMENT_TARGET = 17.0;")
        lines.append("\t\t\t\tLD_RUNPATH_SEARCH_PATHS = (")
        lines.append("\t\t\t\t\t\"$(inherited)\",")
        lines.append("\t\t\t\t\t\"@executable_path/Frameworks\",")
        lines.append("\t\t\t\t);")
        lines.append(f"\t\t\t\tMARKETING_VERSION = {VERSION};")
        lines.append("\t\t\t\tPRODUCT_BUNDLE_IDENTIFIER = \"app.aether.ios\";")
        lines.append("\t\t\t\tPRODUCT_NAME = \"$(TARGET_NAME)\";")
        lines.append("\t\t\t\tSWIFT_EMIT_LOC_STRINGS = YES;")
        lines.append("\t\t\t\tSWIFT_VERSION = 5.0;")
        lines.append("\t\t\t\tTARGETED_DEVICE_FAMILY = \"1,2\";")
        for k, v in extra.items():
            lines.append(f"\t\t\t\t{k} = {v};")
        lines.append("\t\t\t};")
        lines.append(f"\t\t\tname = {name};")
        lines.append("\t\t};")
    target_config(config_debug_target, "Debug", {})
    target_config(config_release_target, "Release", {})
    lines.append("/* End XCBuildConfiguration section */")
    lines.append("")
    lines.append("/* Begin XCConfigurationList section */")
    lines.append(f'\t\t{config_list_proj} /* Build configuration list for PBXProject "AETHER-iOS" */ = {{')
    lines.append("\t\t\tisa = XCConfigurationList;")
    lines.append("\t\t\tbuildConfigurations = (")
    lines.append(f'\t\t\t\t{config_debug_proj} /* Debug */,')
    lines.append(f'\t\t\t\t{config_release_proj} /* Release */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\tdefaultConfigurationIsVisible = 0;")
    lines.append("\t\t\tdefaultConfigurationName = Release;")
    lines.append("\t\t};")
    lines.append(f'\t\t{config_list_target} /* Build configuration list for PBXNativeTarget "AETHER-iOS" */ = {{')
    lines.append("\t\t\tisa = XCConfigurationList;")
    lines.append("\t\t\tbuildConfigurations = (")
    lines.append(f'\t\t\t\t{config_debug_target} /* Debug */,')
    lines.append(f'\t\t\t\t{config_release_target} /* Release */,')
    lines.append("\t\t\t);")
    lines.append("\t\t\tdefaultConfigurationIsVisible = 0;")
    lines.append("\t\t\tdefaultConfigurationName = Release;")
    lines.append("\t\t};")
    lines.append("/* End XCConfigurationList section */")
    lines.append("};")
    lines.append("\trootObject = " + proj_id + " /* Project object */;")
    lines.append("}")

    os.makedirs(PROJ, exist_ok=True)
    out = os.path.join(PROJ, "project.pbxproj")
    with open(out, "w") as f:
        f.write("\n".join(lines) + "\n")
    print(f"Wrote {out} ({len(lines)} lines)")

if __name__ == "__main__":
    main()
