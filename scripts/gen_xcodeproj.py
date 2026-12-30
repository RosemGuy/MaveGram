#!/usr/bin/env python3
"""Генерирует MaveGram.xcodeproj для Xcode 5.1.1 (objectVersion 46, SDK 10.9, цель 10.8).
Запуск из корня проекта: python3 scripts/gen_xcodeproj.py
"""
import hashlib
import os

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
SOURCES = sorted(f for f in os.listdir(os.path.join(ROOT, "Sources")) if f.endswith((".m", ".h")) and f != "MGApiKeys.h")


def uid(name):
    return hashlib.md5(name.encode()).hexdigest()[:24].upper()


def q(s):
    """Кавычки для значений pbxproj, где они нужны."""
    if s and all(c.isalnum() or c in "._/$" for c in s):
        return s
    return '"' + s.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


APP_SCRIPT = r'''TDJSON="${SRCROOT}/vendor/out/lib/libtdjson.dylib"
APP="${TARGET_BUILD_DIR}/${WRAPPER_NAME}"
if [ -f "$TDJSON" ]; then
    mkdir -p "$APP/Contents/Frameworks"
    cp "$TDJSON" "$APP/Contents/Frameworks/libtdjson.dylib"
    chmod u+w "$APP/Contents/Frameworks/libtdjson.dylib"
    /bin/bash "${SRCROOT}/scripts/bundle_dylibs.sh" "$APP"
else
    echo "warning: vendor/out/lib/libtdjson.dylib not found - build the TDLib target (scripts/build_tdlib.sh) first"
fi
for LIB in libwebpdecoder libopus; do
    if [ -f "${SRCROOT}/vendor/out/lib/$LIB.dylib" ]; then
        mkdir -p "$APP/Contents/Frameworks"
        cp "${SRCROOT}/vendor/out/lib/$LIB.dylib" "$APP/Contents/Frameworks/$LIB.dylib"
    else
        echo "warning: vendor/out/lib/$LIB.dylib not found - run scripts/build_codecs.sh for stickers and voice messages"
    fi
done
'''

TDLIB_SCRIPT = r'''cd "${SRCROOT}"
/bin/bash scripts/build_tdlib.sh
'''

FRAMEWORKS = ["Cocoa.framework", "ApplicationServices.framework", "AVFoundation.framework", "CoreMedia.framework", "QuartzCore.framework"]

objs = {}  # section -> list of (id, comment, body)


def add(section, oid, comment, body):
    objs.setdefault(section, []).append((oid, comment, body))


# --- Файлы ---
src_refs, build_srcs = [], []
for f in SOURCES:
    ftype = "sourcecode.c.objc" if f.endswith(".m") else "sourcecode.c.h"
    ref = uid("ref:" + f)
    add("PBXFileReference", ref, f,
        "{isa = PBXFileReference; lastKnownFileType = %s; path = %s; sourceTree = \"<group>\"; }" % (ftype, q(f)))
    src_refs.append((ref, f))
    if f.endswith(".m"):
        bf = uid("build:" + f)
        add("PBXBuildFile", bf, f + " in Sources", "{isa = PBXBuildFile; fileRef = %s /* %s */; }" % (ref, f))
        build_srcs.append((bf, f))

res_refs = []
RES_BUNDLED = [("AppIcon.icns", "image.icns"), ("LoginLogo.png", "image.png"), ("LoginLogo@2x.png", "image.png"),
               ("en.lproj", "folder"), ("ru.lproj", "folder")]
for f, ftype in [("Info.plist", "text.plist.xml")] + RES_BUNDLED:
    ref = uid("ref:" + f)
    add("PBXFileReference", ref, f,
        "{isa = PBXFileReference; lastKnownFileType = %s; path = %s; sourceTree = \"<group>\"; }" % (ftype, q(f)))
    res_refs.append((ref, f))
res_builds = []
for f, _ in RES_BUNDLED:
    b = uid("build:" + f)
    add("PBXBuildFile", b, f + " in Resources", "{isa = PBXBuildFile; fileRef = %s /* %s */; }" % (uid("ref:" + f), q(f)))
    res_builds.append((b, f + " in Resources"))

script_refs = []
for f, ftype in [("build_tdlib.sh", "text.script.sh"), ("bundle_dylibs.sh", "text.script.sh"),
                 ("gen_xcodeproj.py", "text.script.python"), ("make_icon.py", "text.script.python")]:
    ref = uid("ref:scripts/" + f)
    add("PBXFileReference", ref, f,
        "{isa = PBXFileReference; lastKnownFileType = %s; path = %s; sourceTree = \"<group>\"; }" % (ftype, q(f)))
    script_refs.append((ref, f))

readme = uid("ref:README.md")
add("PBXFileReference", readme, "README.md",
    "{isa = PBXFileReference; lastKnownFileType = net.daringfireball.markdown; path = README.md; sourceTree = \"<group>\"; }")

fw_refs, fw_builds = [], []
for fw in FRAMEWORKS:
    ref = uid("ref:" + fw)
    add("PBXFileReference", ref, fw,
        "{isa = PBXFileReference; lastKnownFileType = wrapper.framework; name = %s; path = System/Library/Frameworks/%s; sourceTree = SDKROOT; }" % (fw, fw))
    bf = uid("build:" + fw)
    add("PBXBuildFile", bf, fw + " in Frameworks", "{isa = PBXBuildFile; fileRef = %s /* %s */; }" % (ref, fw))
    fw_refs.append((ref, fw))
    fw_builds.append((bf, fw))

product = uid("product:MaveGram.app")
add("PBXFileReference", product, "MaveGram.app",
    "{isa = PBXFileReference; explicitFileType = wrapper.application; includeInIndex = 0; path = MaveGram.app; sourceTree = BUILT_PRODUCTS_DIR; }")


# --- Группы ---
def group(name, children, path=None, gid=None):
    gid = gid or uid("group:" + name)
    kids = "".join("\n\t\t\t\t%s /* %s */," % c for c in children)
    p = ("path = %s; " % q(path)) if path else ""
    n = ("name = %s; " % q(name)) if not path or path != name else ""
    add("PBXGroup", gid, name, "{\n\t\t\tisa = PBXGroup;\n\t\t\tchildren = (%s\n\t\t\t);\n\t\t\t%s%ssourceTree = \"<group>\";\n\t\t}" % (kids, n, p))
    return gid


g_src = group("Sources", src_refs, path="Sources")
g_res = group("Resources", res_refs, path="Resources")
g_scripts = group("scripts", script_refs, path="scripts")
g_fw = group("Frameworks", fw_refs)
g_prod = group("Products", [(product, "MaveGram.app")])
main_group = group("MaveGram", [(g_src, "Sources"), (g_res, "Resources"), (g_scripts, "scripts"),
                               (readme, "README.md"), (g_fw, "Frameworks"), (g_prod, "Products")],
                   gid=uid("group:main"))


# --- Фазы сборки ---
def phase(section, pid, name, files, extra=""):
    kids = "".join("\n\t\t\t\t%s /* %s */," % f for f in files)
    add(section, pid, name, "{\n\t\t\tisa = %s;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (%s\n\t\t\t);\n%s\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t}" % (section, kids, extra))


p_src = uid("phase:sources")
p_fw = uid("phase:frameworks")
p_res = uid("phase:resources")
p_script = uid("phase:bundle-tdlib")
p_tdlib = uid("phase:build-tdlib")
phase("PBXSourcesBuildPhase", p_src, "Sources", [(b, f + " in Sources") for b, f in build_srcs])
phase("PBXFrameworksBuildPhase", p_fw, "Frameworks", [(b, f + " in Frameworks") for b, f in fw_builds])
phase("PBXResourcesBuildPhase", p_res, "Resources", res_builds)


def script_phase(pid, name, script):
    add("PBXShellScriptBuildPhase", pid, name,
        "{\n\t\t\tisa = PBXShellScriptBuildPhase;\n\t\t\tbuildActionMask = 2147483647;\n\t\t\tfiles = (\n\t\t\t);\n"
        "\t\t\tinputPaths = (\n\t\t\t);\n\t\t\tname = %s;\n\t\t\toutputPaths = (\n\t\t\t);\n"
        "\t\t\trunOnlyForDeploymentPostprocessing = 0;\n\t\t\tshellPath = /bin/sh;\n\t\t\tshellScript = %s;\n"
        "\t\t\tshowEnvVarsInLog = 0;\n\t\t}" % (q(name), q(script)))


script_phase(p_script, "Embed TDLib", APP_SCRIPT)
script_phase(p_tdlib, "Build TDLib", TDLIB_SCRIPT)


# --- Настройки сборки ---
def settings(d):
    return "".join("\n\t\t\t\t%s = %s;" % (k, v if v.startswith("(") else q(v)) for k, v in sorted(d.items()))


def config(cid, name, d):
    add("XCBuildConfiguration", cid, name,
        "{\n\t\t\tisa = XCBuildConfiguration;\n\t\t\tbuildSettings = {%s\n\t\t\t};\n\t\t\tname = %s;\n\t\t}" % (settings(d), name))


def config_list(lid, comment, ids):
    kids = "".join("\n\t\t\t\t%s /* %s */," % c for c in ids)
    add("XCConfigurationList", lid, comment,
        "{\n\t\t\tisa = XCConfigurationList;\n\t\t\tbuildConfigurations = (%s\n\t\t\t);\n"
        "\t\t\tdefaultConfigurationIsVisible = 0;\n\t\t\tdefaultConfigurationName = Release;\n\t\t}" % kids)


common = {
    "ALWAYS_SEARCH_USER_PATHS": "NO",
    "ARCHS": "x86_64",
    "CLANG_ENABLE_OBJC_ARC": "YES",
    "CLANG_ENABLE_MODULES": "NO",
    "CLANG_WARN_EMPTY_BODY": "YES",
    "CLANG_WARN_OBJC_ROOT_CLASS": "YES_ERROR",
    "GCC_C_LANGUAGE_STANDARD": "gnu99",
    "GCC_WARN_UNUSED_VARIABLE": "YES",
    "GCC_WARN_ABOUT_DEPRECATED_FUNCTIONS": "NO",
    "MACOSX_DEPLOYMENT_TARGET": "10.8",
    "SDKROOT": "macosx",
}
proj_debug = dict(common, COPY_PHASE_STRIP="NO", GCC_OPTIMIZATION_LEVEL="0", ONLY_ACTIVE_ARCH="YES",
                  DEBUG_INFORMATION_FORMAT="dwarf", GCC_PREPROCESSOR_DEFINITIONS='("DEBUG=1", "$(inherited)")')
proj_release = dict(common, COPY_PHASE_STRIP="YES", GCC_OPTIMIZATION_LEVEL="s",
                    DEBUG_INFORMATION_FORMAT="dwarf-with-dsym")
target_common = {
    "INFOPLIST_FILE": "Resources/Info.plist",
    "PRODUCT_NAME": "MaveGram",
    "WRAPPER_EXTENSION": "app",
    "DEAD_CODE_STRIPPING": "YES",
    # Ключи API можно вшить: MG_API_ID = 12345, MG_API_HASH = abcdef... (пусто — спросит при запуске)
    "MG_API_ID": "0",
    "MG_API_HASH": "",
    "GCC_PREPROCESSOR_DEFINITIONS": '("MG_DEFAULT_API_ID=$(MG_API_ID)", "MG_DEFAULT_API_HASH=\\\\\\"$(MG_API_HASH)\\\\\\"", "$(inherited)")',
}

c_pd, c_pr = uid("cfg:proj:debug"), uid("cfg:proj:release")
c_td, c_tr = uid("cfg:app:debug"), uid("cfg:app:release")
c_ld, c_lr = uid("cfg:tdlib:debug"), uid("cfg:tdlib:release")
config(c_pd, "Debug", proj_debug)
config(c_pr, "Release", proj_release)
config(c_td, "Debug", target_common)
config(c_tr, "Release", target_common)
config(c_ld, "Debug", {"PRODUCT_NAME": "TDLib"})
config(c_lr, "Release", {"PRODUCT_NAME": "TDLib"})
l_proj, l_app, l_tdlib = uid("list:proj"), uid("list:app"), uid("list:tdlib")
config_list(l_proj, 'Build configuration list for PBXProject "MaveGram"', [(c_pd, "Debug"), (c_pr, "Release")])
config_list(l_app, 'Build configuration list for PBXNativeTarget "MaveGram"', [(c_td, "Debug"), (c_tr, "Release")])
config_list(l_tdlib, 'Build configuration list for PBXAggregateTarget "TDLib"', [(c_ld, "Debug"), (c_lr, "Release")])

# --- Цели ---
t_app, t_tdlib = uid("target:app"), uid("target:tdlib")
add("PBXNativeTarget", t_app, "MaveGram",
    "{\n\t\t\tisa = PBXNativeTarget;\n\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXNativeTarget \"MaveGram\" */;\n"
    "\t\t\tbuildPhases = (\n\t\t\t\t%s /* Sources */,\n\t\t\t\t%s /* Frameworks */,\n\t\t\t\t%s /* Resources */,\n\t\t\t\t%s /* Embed TDLib */,\n\t\t\t);\n"
    "\t\t\tbuildRules = (\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t);\n\t\t\tname = MaveGram;\n\t\t\tproductName = MaveGram;\n"
    "\t\t\tproductReference = %s /* MaveGram.app */;\n\t\t\tproductType = \"com.apple.product-type.application\";\n\t\t}"
    % (l_app, p_src, p_fw, p_res, p_script, product))
add("PBXAggregateTarget", t_tdlib, "TDLib",
    "{\n\t\t\tisa = PBXAggregateTarget;\n\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXAggregateTarget \"TDLib\" */;\n"
    "\t\t\tbuildPhases = (\n\t\t\t\t%s /* Build TDLib */,\n\t\t\t);\n\t\t\tdependencies = (\n\t\t\t);\n"
    "\t\t\tname = TDLib;\n\t\t\tproductName = TDLib;\n\t\t}" % (l_tdlib, p_tdlib))

root = uid("project")
add("PBXProject", root, "Project object",
    "{\n\t\t\tisa = PBXProject;\n\t\t\tattributes = {\n\t\t\t\tLastUpgradeCheck = 0510;\n\t\t\t};\n"
    "\t\t\tbuildConfigurationList = %s /* Build configuration list for PBXProject \"MaveGram\" */;\n"
    "\t\t\tcompatibilityVersion = \"Xcode 3.2\";\n\t\t\tdevelopmentRegion = English;\n\t\t\thasScannedForEncodings = 0;\n"
    "\t\t\tknownRegions = (\n\t\t\t\ten,\n\t\t\t\tru,\n\t\t\t);\n\t\t\tmainGroup = %s;\n\t\t\tproductRefGroup = %s /* Products */;\n"
    "\t\t\tprojectDirPath = \"\";\n\t\t\tprojectRoot = \"\";\n\t\t\ttargets = (\n\t\t\t\t%s /* MaveGram */,\n\t\t\t\t%s /* TDLib */,\n\t\t\t);\n\t\t}"
    % (l_proj, main_group, g_prod, t_app, t_tdlib))

# --- Запись ---
order = ["PBXAggregateTarget", "PBXBuildFile", "PBXFileReference", "PBXFrameworksBuildPhase", "PBXGroup",
         "PBXNativeTarget", "PBXProject", "PBXResourcesBuildPhase", "PBXShellScriptBuildPhase",
         "PBXSourcesBuildPhase", "XCBuildConfiguration", "XCConfigurationList"]
out = ["// !$*UTF8*$!", "{", "\tarchiveVersion = 1;", "\tclasses = {", "\t};", "\tobjectVersion = 46;", "\tobjects = {", ""]
for sec in order:
    out.append("/* Begin %s section */" % sec)
    for oid, comment, body in sorted(objs.get(sec, [])):
        out.append("\t\t%s /* %s */ = %s;" % (oid, comment, body))
    out.append("/* End %s section */" % sec)
    out.append("")
out += ["\t};", "\trootObject = %s /* Project object */;" % root, "}", ""]

proj = os.path.join(ROOT, "MaveGram.xcodeproj")
os.makedirs(proj, exist_ok=True)
with open(os.path.join(proj, "project.pbxproj"), "w", encoding="utf-8") as f:
    f.write("\n".join(out))
print("written", os.path.join(proj, "project.pbxproj"))
