#!/usr/bin/env python3
"""生成 Nqwb.xcodeproj/project.pbxproj（不需要 XcodeGen）。在工程根目录运行：python3 tools/gen_pbxproj.py
加了新的 .swift / .c / .h 文件，把文件名加到下面的列表里再运行一次。

Bundle ID 只在一个地方：下面 proj 设置里的 NQ_BUNDLE_ID（主程序 = 它，键盘扩展 = 它 + ".keyboard"）。
  念青倉頡 TrollStore 版用 com.nianqing.nqcangjie；
  上架 App Store 時改成 com.nianqing.cangjie，重新运行本脚本即可（见 docs/App Store 上架操作说明.md）。
  GitHub Actions 的假签名会从编译好的 Info.plist 读出 Bundle ID 再写进 entitlements，不用另改。"""
import hashlib, os

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), '..')

def oid(*parts):
    return hashlib.md5('/'.join(parts).encode()).hexdigest()[:24].upper()

def q(s):
    s = str(s)
    if s and all((c.isascii() and c.isalnum()) or c in '._/' for c in s):
        return s
    return '"' + s.replace('\\', '\\\\').replace('"', '\\"') + '"'

app_src = ['NqwbApp.swift', 'ContentView.swift', 'AboutPages.swift', 'Purchase.swift', 'SettingsTabs.swift']   # 2026-12-07：SettingsTabs.swift（設定頁改版：底部四標籤，同五筆）   # build-48：AboutPages.swift（隐私政策、开源许可、示例词库）   # 念青輸入法：Purchase.swift（內購「完整版」，StoreKit 2，只在 NQ_APPSTORE 編入 StoreKit）
# build-35：主程序也编 C——「导入词库」读 Windows .MB（Core/nqmbimport.c + mbtxt.c + mbtable.c + mbcrypt.c），桥接头 App/Nqwb-App-Bridging-Header.h
app_core_c = ['nqmbimport.c', 'mbtxt.c', 'mbtable.c', 'mbcrypt.c']
kb_src = ['KeyboardViewController.swift', 'KeyboardView.swift', 'CandidateBar.swift', 'Panels.swift',
          'Engine.swift', 'Settings.swift', 'Theme.swift', 'Learn.swift', 'MorePanels.swift', 'EmojiData.swift', 'EnglishWords.swift', 'EnglishSuggest.swift', 'T9View.swift',
          'PunctKey.swift', 'HelpText.swift', 'SettingsPages.swift', 'SharedSettings.swift', 'KeepRule.swift', 'FirstFrame.swift',
          'IdleChars.swift', 'ImportDict.swift',
          'SpaceSeg.swift',   # 2026-12-06：空格上屏的整句切分（DP，純函數）
          'AdjacentKey.swift',   # 1.0.1：AdjacentKey.swift（邻键纠错的纯判断，单元测试 tools/test/adjkey）
          'EmojiKeywords.swift', 'EmojiKeywordsData.swift',
          'SkinManifest.swift', 'Skin.swift', 'PhotoSkin.swift',   # 2026-12-07：整圖皮膚（主程式也編）
          'Calc.swift',   # 2026-12-07：候選欄計算器（同五筆）
          'NativeGeometry.swift',   # 2026-12-12：iPhone 豎屏字母區原生幾何（三款共用，單元測試 tools/test/nativegeom）
          'URLClean.swift',   # 2026-12-10：粘貼去除網址追蹤參數（與五筆逐字節相同）
          'AtPhraseEditor.swift',   # 2026-12-13：键盘里编辑 @键短语（三款共用，逐字节一致）
          'CommaDotKey.swift',   # 2026-12-13：英文「? , .」/ 中文「？ ，。」键面（三款共用，逐字节一致，单元测试 tools/test/commadot）
          'AtPhrase.swift',   # 2026-12-10：@鍵短語（主程式也編：設定頁規範化；與五筆逐字節相同）
          'StartupLog.swift',   # 2026-12-06：鍵盤啟動 / 出現記錄（所有版本；主程式也編，用來查看；同五筆）
          'ColorThemes.swift',   # 2026-12-13：彩色主題 彩虹 / 極光幻彩 色值（三款共用，逐字節一致，單元測試 tools/test/colorthemes；主程式也編）
          'PopupBadge.swift',   # 2026-12-12：长按弹出层「全 / 半」角标（三款共用，单元测试 tools/test/popupbadge）
          'NqCj.swift', 'CjGuess.swift', 'NqT2S.swift', 'Phonetic.swift', 'BarExtras.swift']   # 念青倉頡：NqCj.swift（字根鍵帽等常量，主程序也編）、CjGuess.swift（倉頡猜詞 / 聯想，只鍵盤）、NqT2S.swift（打繁出簡，只鍵盤）   # 1.0.1：皮肤框架（SkinManifest.swift 只用 Foundation，主程序也编；Skin.swift 是 UIKit 贴图）   # 1.0.1：表情候选（EmojiKeywordsData.swift 由 tools/gen_emoji_kw.py 从 CLDR 49 生成）   # build-48：去掉 StoreOrigin.swift（名称 / 来自 App Store 校验全部版本去掉）
# 2026-11-28：BarExtras.swift（編碼條右側日期 / 時間 / 表情，只用 Foundation，只鍵盤；單元測試 tools/test/barextras）
# build-19：PunctKey.swift（快捷标点键位）、HelpText.swift（使用说明正文）、SharedSettings.swift（共享设置 / 分组）主程序也编译
# build-26：IdleChars.swift（默认候选字）、StoreOrigin.swift（App Store 版“来自 App Store”校验结果，NQ_APPSTORE）两边都编译
# build-28：ImportDict.swift（导入词库）两边都编译
app_shared = ['PunctKey.swift', 'HelpText.swift', 'SharedSettings.swift', 'IdleChars.swift', 'ImportDict.swift', 'SkinManifest.swift', 'PhotoSkin.swift', 'NqCj.swift', 'StartupLog.swift', 'AtPhrase.swift', 'ColorThemes.swift']
core_c = ['nqcore.c', 'nqt9.c', 'engine.c', 's2t.c', 'mbtable.c', 'mbcrypt.c', 'pinyin.c', 'nqmbimport.c', 'mbtxt.c']   # build-35：nqmbimport.c / mbtxt.c（导入 .MB）
core_h = ['nqcore.h', 'nqpriv.h', 'engine.h',   # build-48：去掉 nqhash.h / nqname.h（名称校验）
           'mbtable.h', 'mbcrypt.h', 'pinyin.h', 'lxkhdata.h', 'nqmbimport.h', 'mbtxt.h']
# build-35：98 版码表和拼音库（tools/test/wbdata/Nqwb98.MB、tools/test/wbdata/Pinyin98.nqpy）也进键盘扩展
kb_res_files = ['NqCj5.MB', 'NqCj3.MB', 'NqCj5Z.MB', 'NqCj3Z.MB', 'NqQuick.MB', 'NqCjGuess.dat', 'NqCj3Guess.dat', 'NqT2S.dat', 'NqS2T.dat', 'NqWordAssoc.dat', 'NqZhuyin.dat', 'NqJyut.dat', 'NqCharFreq.dat']   # 注音 / 粵拼：tools/gen_zhuyin.py、gen_jyutping.py；NqWordAssoc.dat：build.sh   # 念青倉頡：tools/cangjie/build.sh 由 data/ 生成（五笔碼表 / 拼音庫不進 App，移到 tools/test/wbdata/ 只供 Core 測試）
# 1.0.1：内置皮肤（Keyboard/Skins/ 下的 skin_<id>.json 和图，打包时平铺在键盘扩展根目录）
skin_res = sorted('Skins/' + n for n in os.listdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), '..', 'Keyboard', 'Skins'))
                  if n.endswith('.png') or n.endswith('.json') or n.endswith('.jpg'))   # 2026-12-07：整圖皮膚 skin_photo_<名>_light/_dark.jpg
kb_res_files = kb_res_files + skin_res   # build-51：新世纪   # build-34：lxkhdata.h（联想靠后词表，tools/gen_lxkh.py 生成）

def ftype(n):
    return {'.swift': 'sourcecode.swift', '.c': 'sourcecode.c.c', '.h': 'sourcecode.c.h',
            '.plist': 'text.plist.xml', '.xcassets': 'folder.assetcatalog', '.MB': 'file', '.nqpy': 'file', '.dat': 'file', '.xcprivacy': 'text.xml',
            '.entitlements': 'text.plist.entitlements', '.png': 'image.png', '.jpg': 'image.jpeg', '.json': 'text.json', '.strings': 'text.plist.strings'}[os.path.splitext(n)[1]]

objs = {}  # id -> (isa, body lines)
def add(i, isa, fields):
    objs[i] = (isa, fields)

# file refs
refs = {}
def fref(group, name):
    i = oid('ref', group, name)
    refs[(group, name)] = i
    add(i, 'PBXFileReference', [('lastKnownFileType', ftype(name)), ('path', q(name)), ('sourceTree', '"<group>"')])
    return i

for n in app_src + ['Assets.xcassets', 'PrivacyInfo.xcprivacy', 'Nqwb-App-Bridging-Header.h', 'Nqwb.entitlements']: fref('App', n)
for n in kb_src + ['Nqwb-Bridging-Header.h', 'Info.plist'] + kb_res_files + ['PrivacyInfo.xcprivacy', 'NqwbKeyboard.entitlements']: fref('Keyboard', n)
for n in core_c + core_h: fref('Core', n)

# 2026-12-04：簡繁兩種語言（App Store「語言」顯示 簡體中文、繁體中文）——App 與鍵盤各一個 InfoPlist.strings 變體組（zh-Hant / zh-Hans .lproj）
LOCALES = ['zh-Hant', 'zh-Hans']
def variant(group, name):
    kids = []
    for loc in LOCALES:
        i = oid('ref', group, loc, name)
        add(i, 'PBXFileReference', [('lastKnownFileType', ftype(name)), ('name', q(loc)), ('path', q(f'{loc}.lproj/{name}')), ('sourceTree', '"<group>"')])
        kids.append(i)
    v = oid('variant', group, name)
    add(v, 'PBXVariantGroup', [('children', '(\n' + ''.join(f'\t\t\t\t{c},\n' for c in kids) + '\t\t\t)'), ('name', q(name)), ('sourceTree', '"<group>"')])
    refs[(group, name)] = v
    return v
variant('App', 'InfoPlist.strings')
variant('Keyboard', 'InfoPlist.strings')
fref('App', 'Info.plist')

APP_PRODUCT = oid('product', 'app')
KB_PRODUCT = oid('product', 'kb')
add(APP_PRODUCT, 'PBXFileReference', [('explicitFileType', 'wrapper.application'), ('includeInIndex', '0'),
                                      ('path', 'Nqwb.app'), ('sourceTree', 'BUILT_PRODUCTS_DIR')])
add(KB_PRODUCT, 'PBXFileReference', [('explicitFileType', '"wrapper.app-extension"'), ('includeInIndex', '0'),
                                     ('path', 'NqwbKeyboard.appex'), ('sourceTree', 'BUILT_PRODUCTS_DIR')])

def bfile(tag, ref, settings=None):
    i = oid('bf', tag, ref)
    f = [('fileRef', ref)]
    if settings: f.append(('settings', settings))
    add(i, 'PBXBuildFile', f)
    return i

# groups
def group(name, children, path=None):
    i = oid('group', name)
    f = [('children', '(\n' + ''.join(f'\t\t\t\t{c},\n' for c in children) + '\t\t\t)')]
    if path: f.append(('path', path))
    else: f.append(('name', name)) if name != 'main' else None
    f.append(('sourceTree', '"<group>"'))
    add(i, 'PBXGroup', f)
    return i

g_app = group('App', [refs[('App', n)] for n in app_src + ['Assets.xcassets', 'PrivacyInfo.xcprivacy', 'Nqwb-App-Bridging-Header.h', 'Nqwb.entitlements', 'Info.plist', 'InfoPlist.strings']], 'App')
g_kb = group('Keyboard', [refs[('Keyboard', n)] for n in kb_src + ['Nqwb-Bridging-Header.h', 'Info.plist'] + kb_res_files + ['PrivacyInfo.xcprivacy', 'NqwbKeyboard.entitlements', 'InfoPlist.strings']], 'Keyboard')
g_core = group('Core', [refs[('Core', n)] for n in core_c + core_h], 'Core')
g_prod = group('Products', [APP_PRODUCT, KB_PRODUCT])
g_main = group('main', [g_app, g_kb, g_core, g_prod])

# phases
def phase(isa, tag, files, extra=None):
    i = oid('phase', tag)
    f = [('buildActionMask', '2147483647'),
         ('files', '(\n' + ''.join(f'\t\t\t\t{x},\n' for x in files) + '\t\t\t)'),
         ('runOnlyForDeploymentPostprocessing', '0')]
    if extra: f = extra + f
    add(i, isa, f)
    return i

app_sources = phase('PBXSourcesBuildPhase', 'app-src', [bfile('app', refs[('App', n)]) for n in app_src]
                    + [bfile('app', refs[('Keyboard', n)]) for n in app_shared]
                    + [bfile('app', refs[('Core', n)]) for n in app_core_c])
app_fw = phase('PBXFrameworksBuildPhase', 'app-fw', [])
app_res = phase('PBXResourcesBuildPhase', 'app-res', [bfile('app', refs[('App', 'Assets.xcassets')]), bfile('app', refs[('App', 'PrivacyInfo.xcprivacy')]),
                                                      bfile('app', refs[('App', 'InfoPlist.strings')])])
embed_bf = bfile('embed', KB_PRODUCT, '{ATTRIBUTES = (RemoveHeadersOnCopy, ); }')
app_embed = phase('PBXCopyFilesBuildPhase', 'app-embed', [embed_bf],
                  [('dstPath', '""'), ('dstSubfolderSpec', '13'), ('name', '"Embed Foundation Extensions"')])

kb_sources = phase('PBXSourcesBuildPhase', 'kb-src',
                   [bfile('kb', refs[('Keyboard', n)]) for n in kb_src] + [bfile('kb', refs[('Core', n)]) for n in core_c])
kb_fw = phase('PBXFrameworksBuildPhase', 'kb-fw', [])
kb_res = phase('PBXResourcesBuildPhase', 'kb-res', [bfile('kb', refs[('Keyboard', n)]) for n in kb_res_files] + [bfile('kb', refs[('Keyboard', 'PrivacyInfo.xcprivacy')]),
                                                   bfile('kb', refs[('Keyboard', 'InfoPlist.strings')])])

PROJECT = oid('project')
KB_TARGET = oid('target', 'kb')
APP_TARGET = oid('target', 'app')

proxy = oid('proxy')
add(proxy, 'PBXContainerItemProxy', [('containerPortal', PROJECT), ('proxyType', '1'),
                                     ('remoteGlobalIDString', KB_TARGET), ('remoteInfo', 'NqwbKeyboard')])
dep = oid('dep')
add(dep, 'PBXTargetDependency', [('target', KB_TARGET), ('targetProxy', proxy)])

def settings_block(d):
    out = '{\n'
    for k in sorted(d):
        out += f'\t\t\t\t{k} = {d[k]};\n'
    return out + '\t\t\t}'

def config(tag, name, d):
    i = oid('cfg', tag, name)
    add(i, 'XCBuildConfiguration', [('buildSettings', settings_block(d)), ('name', name)])
    return i

def cfglist(tag, ids, comment):
    i = oid('cfglist', tag)
    add(i, 'XCConfigurationList', [('buildConfigurations', '(\n' + ''.join(f'\t\t\t\t{x},\n' for x in ids) + '\t\t\t)'),
                                    ('defaultConfigurationIsVisible', '0'), ('defaultConfigurationName', 'Release')])
    return i

common = {
    'ALWAYS_SEARCH_USER_PATHS': 'NO',
    'CLANG_ANALYZER_NONNULL': 'YES',
    'CLANG_CXX_LANGUAGE_STANDARD': '"gnu++20"',
    'CLANG_ENABLE_MODULES': 'YES',
    'CLANG_ENABLE_OBJC_ARC': 'YES',
    'CLANG_WARN_BOOL_CONVERSION': 'YES',
    'CLANG_WARN_EMPTY_BODY': 'YES',
    'CLANG_WARN_INFINITE_RECURSION': 'YES',
    'CLANG_WARN_UNREACHABLE_CODE': 'YES',
    'COPY_PHASE_STRIP': 'NO',
    'ENABLE_STRICT_OBJC_MSGSEND': 'YES',
    'GCC_C_LANGUAGE_STANDARD': 'gnu11',
    'GCC_NO_COMMON_BLOCKS': 'YES',
    'GCC_WARN_64_TO_32_BIT_CONVERSION': 'NO',
    'GCC_WARN_UNDECLARED_SELECTOR': 'YES',
    'GCC_WARN_UNUSED_FUNCTION': 'YES',
    'GCC_WARN_UNUSED_VARIABLE': 'YES',
    # build-35（用户 2026-10-31）：最低 iOS 15.0（build-34 及以前 16.0）。iOS 16+ 的 API 必须用 #available 包起来——
    # Swift 用了没包的新 API 是编译错误；C 里另加 -Werror=unguarded-availability(-new)；CI 还会在编译日志里查“only available in iOS 16+”。
    'IPHONEOS_DEPLOYMENT_TARGET': '15.0',
    'CLANG_WARN_UNGUARDED_AVAILABILITY': 'YES_AGGRESSIVE',
    'OTHER_CFLAGS': '(\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"-Werror=unguarded-availability",\n\t\t\t\t\t"-Werror=unguarded-availability-new",\n\t\t\t\t)',
    'MTL_FAST_MATH': 'YES',
    # ↓↓↓ 改成你自己的（随便起，但全世界唯一），例如 com.zhangsan.nqwb86
    'NQ_BUNDLE_ID': 'com.nianqing.nqcangjie',   # 念青倉頡（2026-11-26：由五笔 com.nianqing.nqwb86 的 wb 部分換成 cangjie；App Store 版 com.nianqing.cangjie）
    'SDKROOT': 'iphoneos',
    'SWIFT_VERSION': '5.0',
}
debug = dict(common, **{
    'DEBUG_INFORMATION_FORMAT': 'dwarf',
    'ENABLE_TESTABILITY': 'YES',
    'GCC_DYNAMIC_NO_PIC': 'NO',
    'GCC_OPTIMIZATION_LEVEL': '0',
    'GCC_PREPROCESSOR_DEFINITIONS': '(\n\t\t\t\t\t"DEBUG=1",\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t)',
    'MTL_ENABLE_DEBUG_INFO': 'INCLUDE_SOURCE',
    'ONLY_ACTIVE_ARCH': 'YES',
    'SWIFT_ACTIVE_COMPILATION_CONDITIONS': 'DEBUG',
    'SWIFT_OPTIMIZATION_LEVEL': '"-Onone"',
})
release = dict(common, **{
    'DEBUG_INFORMATION_FORMAT': '"dwarf-with-dsym"',
    'ENABLE_NS_ASSERTIONS': 'NO',
    'MTL_ENABLE_DEBUG_INFO': 'NO',
    'SWIFT_COMPILATION_MODE': 'wholemodule',
    'SWIFT_OPTIMIZATION_LEVEL': '"-O"',
    'VALIDATE_PRODUCT': 'YES',
})
proj_list = cfglist('project', [config('project', 'Debug', debug), config('project', 'Release', release)], 'project')

app_set = {
    'ASSETCATALOG_COMPILER_APPICON_NAME': 'AppIcon',
    'ASSETCATALOG_COMPILER_GLOBAL_ACCENT_COLOR_NAME': 'AccentColor',
    # build-48（上架预审）：只含 App Group 的 entitlements（$(NQ_BUNDLE_ID) 由 Xcode 展开）
    'CODE_SIGN_ENTITLEMENTS': 'App/Nqwb.entitlements',
    'CODE_SIGN_STYLE': 'Automatic',
    'CURRENT_PROJECT_VERSION': '1',
    'DEVELOPMENT_TEAM': '""',
    'GENERATE_INFOPLIST_FILE': 'YES',
    'INFOPLIST_KEY_CFBundleDisplayName': q('念青輸入法'),
    'INFOPLIST_FILE': 'App/Info.plist',   # 2026-12-04：只放 CFBundleLocalizations（zh-Hant、zh-Hans），其餘照舊由 Xcode 生成並合併
    # build-26（上架必需）：只用系统自带的加密（不联网、不自己加密传输）= 免出口合规文件。主程序 Info.plist 里是 <false/>
    'INFOPLIST_KEY_ITSAppUsesNonExemptEncryption': 'NO',
    'INFOPLIST_KEY_UIApplicationSceneManifest_Generation': 'YES',
    'INFOPLIST_KEY_UIApplicationSupportsIndirectInputEvents': 'YES',
    'INFOPLIST_KEY_UILaunchScreen_Generation': 'YES',
    'INFOPLIST_KEY_UISupportedInterfaceOrientations_iPad': '"UIInterfaceOrientationPortrait UIInterfaceOrientationPortraitUpsideDown UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"',
    'INFOPLIST_KEY_UISupportedInterfaceOrientations_iPhone': '"UIInterfaceOrientationPortrait UIInterfaceOrientationLandscapeLeft UIInterfaceOrientationLandscapeRight"',
    'LD_RUNPATH_SEARCH_PATHS': '(\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"@executable_path/Frameworks",\n\t\t\t\t)',
    'MARKETING_VERSION': '1.0.0',
    'PRODUCT_BUNDLE_IDENTIFIER': '"$(NQ_BUNDLE_ID)"',
    'PRODUCT_NAME': '"$(TARGET_NAME)"',
    'SWIFT_EMIT_LOC_STRINGS': 'YES',
    'SWIFT_OBJC_BRIDGING_HEADER': '"App/Nqwb-App-Bridging-Header.h"',
    'HEADER_SEARCH_PATHS': '"$(SRCROOT)/Core"',
    'TARGETED_DEVICE_FAMILY': '"1,2"',
}
kb_set = {
    'APPLICATION_EXTENSION_API_ONLY': 'YES',
    'CODE_SIGN_ENTITLEMENTS': 'Keyboard/NqwbKeyboard.entitlements',   # build-48（上架预审）
    'CODE_SIGN_STYLE': 'Automatic',
    'CURRENT_PROJECT_VERSION': '1',
    'DEVELOPMENT_TEAM': '""',
    'GENERATE_INFOPLIST_FILE': 'NO',
    'HEADER_SEARCH_PATHS': '"$(SRCROOT)/Core"',
    'INFOPLIST_FILE': 'Keyboard/Info.plist',
    'LD_RUNPATH_SEARCH_PATHS': '(\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"@executable_path/Frameworks",\n\t\t\t\t\t"@executable_path/../../Frameworks",\n\t\t\t\t)',
    'OTHER_LDFLAGS': '(\n\t\t\t\t\t"$(inherited)",\n\t\t\t\t\t"-framework",\n\t\t\t\t\tCoreFoundation,\n\t\t\t\t)',
    'MARKETING_VERSION': '1.0.0',
    'PRODUCT_BUNDLE_IDENTIFIER': '"$(NQ_BUNDLE_ID).keyboard"',
    'PRODUCT_NAME': '"$(TARGET_NAME)"',
    'SKIP_INSTALL': 'YES',
    'SWIFT_EMIT_LOC_STRINGS': 'YES',
    'SWIFT_OBJC_BRIDGING_HEADER': '"Keyboard/Nqwb-Bridging-Header.h"',
    'TARGETED_DEVICE_FAMILY': '"1,2"',
}
app_list = cfglist('app', [config('app', 'Debug', app_set), config('app', 'Release', app_set)], 'app')
kb_list = cfglist('kb', [config('kb', 'Debug', kb_set), config('kb', 'Release', kb_set)], 'kb')

def target(i, name, lst, phases, deps, product, ptype):
    add(i, 'PBXNativeTarget', [
        ('buildConfigurationList', lst),
        ('buildPhases', '(\n' + ''.join(f'\t\t\t\t{p},\n' for p in phases) + '\t\t\t)'),
        ('buildRules', '(\n\t\t\t)'),
        ('dependencies', '(\n' + ''.join(f'\t\t\t\t{d},\n' for d in deps) + '\t\t\t)'),
        ('name', name), ('productName', name), ('productReference', product),
        ('productType', f'"{ptype}"')])

target(APP_TARGET, 'Nqwb', app_list, [app_sources, app_fw, app_res, app_embed], [dep], APP_PRODUCT,
       'com.apple.product-type.application')
target(KB_TARGET, 'NqwbKeyboard', kb_list, [kb_sources, kb_fw, kb_res], [], KB_PRODUCT,
       'com.apple.product-type.app-extension')

add(PROJECT, 'PBXProject', [
    ('attributes', '{\n\t\t\t\tBuildIndependentTargetsInParallel = 1;\n\t\t\t\tLastSwiftUpdateCheck = 1500;\n'
                   '\t\t\t\tLastUpgradeCheck = 1500;\n\t\t\t\tTargetAttributes = {\n'
                   f'\t\t\t\t\t{APP_TARGET} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;\n\t\t\t\t\t}};\n'
                   f'\t\t\t\t\t{KB_TARGET} = {{\n\t\t\t\t\t\tCreatedOnToolsVersion = 15.0;\n\t\t\t\t\t}};\n'
                   '\t\t\t\t};\n\t\t\t}'),
    ('buildConfigurationList', proj_list),
    ('compatibilityVersion', '"Xcode 14.0"'),
    ('developmentRegion', '"zh-Hant"'),   # 念青輸入法（2026-11-28 批次 C）：開發語言 / 已知地區改 zh-Hant（App 生成的 Info.plist CFBundleDevelopmentRegion = $(DEVELOPMENT_LANGUAGE) 跟着變）
    ('hasScannedForEncodings', '0'),
    ('knownRegions', '(\n\t\t\t\ten,\n\t\t\t\tBase,\n\t\t\t\t"zh-Hant",\n\t\t\t\t"zh-Hans",\n\t\t\t)'),   # 2026-12-04：加 zh-Hans
    ('mainGroup', g_main),
    ('productRefGroup', g_prod),
    ('projectDirPath', '""'),
    ('projectRoot', '""'),
    ('targets', f'(\n\t\t\t\t{APP_TARGET},\n\t\t\t\t{KB_TARGET},\n\t\t\t)'),
])

out = ['// !$*UTF8*$!', '{', '\tarchiveVersion = 1;', '\tclasses = {', '\t};', '\tobjectVersion = 56;', '\tobjects = {']
for isa in sorted({v[0] for v in objs.values()}):
    out.append(f'\n/* Begin {isa} section */')
    for i, (is_, fields) in sorted(objs.items()):
        if is_ != isa: continue
        if isa in ('PBXBuildFile', 'PBXFileReference'):
            out.append(f'\t\t{i} = {{isa = {isa}; ' + ''.join(f'{k} = {v}; ' for k, v in fields) + '};')
        else:
            out.append(f'\t\t{i} = {{')
            out.append(f'\t\t\tisa = {isa};')
            for k, v in fields:
                out.append(f'\t\t\t{k} = {v};')
            out.append('\t\t};')
    out.append(f'/* End {isa} section */')
out += ['\t};', f'\trootObject = {PROJECT};', '}', '']
d = os.path.join(ROOT, 'Nqwb.xcodeproj')
os.makedirs(d, exist_ok=True)
open(os.path.join(d, 'project.pbxproj'), 'w', encoding='utf-8').write('\n'.join(out))

# build-27：共享 scheme（xcodebuild archive 必须用 -scheme；以前要在 Mac 上 Xcode 里勾 Shared 再提交，现在由本脚本生成）。
# 只影响 -scheme 的命令（App Store 归档）；TrollStore 版 build-ipa 仍用 -target 编译，不受影响。
def bref(tid, prod, name):
    return (f'            <BuildableReference\n               BuildableIdentifier = "primary"\n               BlueprintIdentifier = "{tid}"\n'
            f'               BuildableName = "{prod}"\n               BlueprintName = "{name}"\n               ReferencedContainer = "container:Nqwb.xcodeproj">\n'
            f'            </BuildableReference>\n')
app_ref = bref(APP_TARGET, 'Nqwb.app', 'Nqwb')
scheme = ('<?xml version="1.0" encoding="UTF-8"?>\n<Scheme\n   LastUpgradeVersion = "1500"\n   version = "1.7">\n'
          '   <BuildAction\n      parallelizeBuildables = "YES"\n      buildImplicitDependencies = "YES">\n      <BuildActionEntries>\n'
          '         <BuildActionEntry\n            buildForTesting = "YES"\n            buildForRunning = "YES"\n            buildForProfiling = "YES"\n'
          '            buildForArchiving = "YES"\n            buildForAnalyzing = "YES">\n' + app_ref +
          '         </BuildActionEntry>\n      </BuildActionEntries>\n   </BuildAction>\n'
          '   <TestAction\n      buildConfiguration = "Debug"\n      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"\n'
          '      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"\n      shouldUseLaunchSchemeArgsEnv = "YES">\n   </TestAction>\n'
          '   <LaunchAction\n      buildConfiguration = "Debug"\n      selectedDebuggerIdentifier = "Xcode.DebuggerFoundation.Debugger.LLDB"\n'
          '      selectedLauncherIdentifier = "Xcode.DebuggerFoundation.Launcher.LLDB"\n      launchStyle = "0"\n      useCustomWorkingDirectory = "NO"\n'
          '      ignoresPersistentStateOnLaunch = "NO"\n      debugDocumentVersioning = "YES"\n      debugServiceExtension = "internal"\n'
          '      allowLocationSimulation = "YES">\n      <BuildableProductRunnable\n         runnableDebuggingMode = "0">\n' +
          app_ref.replace('            ', '         ', 1) + '      </BuildableProductRunnable>\n   </LaunchAction>\n'
          '   <ProfileAction\n      buildConfiguration = "Release"\n      shouldUseLaunchSchemeArgsEnv = "YES"\n      savedToolIdentifier = ""\n'
          '      useCustomWorkingDirectory = "NO"\n      debugDocumentVersioning = "YES">\n   </ProfileAction>\n'
          '   <AnalyzeAction\n      buildConfiguration = "Debug">\n   </AnalyzeAction>\n'
          '   <ArchiveAction\n      buildConfiguration = "Release"\n      revealArchiveInOrganizer = "YES">\n   </ArchiveAction>\n</Scheme>\n')
sd = os.path.join(d, 'xcshareddata', 'xcschemes')
os.makedirs(sd, exist_ok=True)
open(os.path.join(sd, 'Nqwb.xcscheme'), 'w', encoding='utf-8').write(scheme)
print('ok', len(objs))
