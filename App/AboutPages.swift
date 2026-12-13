import SwiftUI
import UIKit

/// build-48（上架預審）：主程式裏的離線隱私政策頁、開源許可全文頁、示例詞庫。
/// 全部是程式裏的固定文字，不聯網、不打開網頁。

/// 離線隱私政策（與 docs/appstore/繁體輸入法_隱私政策.md 同一內容，按 App 內顯示改寫；改政策時兩處一起改，再跑 tools/appstore/gen_html.sh）
struct PrivacyPolicyView: View {
    struct Part: Identifiable { let title: String; let lines: [String]; var id: String { title } }
    static let sections: [Part] = [
        Part(title: "概述", lines: [
            "念青輸入法（包括主程式和「念青輸入法」鍵盤）不收集任何資訊，也不聯網。",
        ]),
        Part(title: "一、不收集任何資訊", lines: [
            "不收集、不保存到本機以外、不上傳你輸入的任何文字。",
            "不收集姓名、電話、電郵、位置、通訊錄、照片、裝置識別碼或任何其他個人資訊。",
            "不包含廣告，不包含任何第三方 SDK、統計或分析工具，不做任何跟蹤。",
        ]),
        Part(title: "二、網絡", lines: [
            "念青輸入法主程式和鍵盤都不進行任何網絡連線，沒有伺服器，也不提供任何互聯網資訊服務。",
            "購買「完整版」（應用內購買）時，由 Apple App Store 處理付款和交易記錄；開發者不會取得你的付款資料，本應用只在本機記錄是否已解鎖。",
            "本應用沒有帳戶，無需登入或註冊。",
        ]),
        Part(title: "三、「允許完全取用」（可選）", lines: [
            "日常打字不需要開啟「允許完全取用」。僅在使用導入的詞庫，或讓本應用中修改的設定、「完整版」解鎖狀態同步到鍵盤時才需要開啟。",
            "開啟後，鍵盤只用它讀取本應用 App Group 共享容器（只在本機）中的設定、導入的詞庫和「完整版」解鎖標記；不聯網，也不收集任何資訊。",
            "剪貼板：只有你在設定中自行開啟「剪貼板記錄」（預設關閉）或在編輯常用語時輕點「貼上」，鍵盤才會讀取系統剪貼板的文字；記錄最多保留最近 20 條，只存在鍵盤本機的存儲空間，不上傳、不同步，關閉開關即清除。",
        ]),
        Part(title: "四、保存在你裝置上的數據", lines: [
            "為了記住你的輸入習慣，以下內容只保存在你的裝置上、本程式自己的存儲空間內，不會離開你的裝置：",
            "自造詞和調整過的重碼順序；連續輸入的詞語搭配和選詞的先後（用於聯想和排序）；常用語、最近使用的表情；剪貼板記錄（僅在你開啟該功能時）；各項設定；導入的詞庫。",
            "刪除本程式即可一併刪除以上全部數據。",
        ]),
        Part(title: "五、兒童", lines: [
            "本程式不收集任何人的資訊，包括兒童。",
        ]),
        Part(title: "六、變更與聯繫", lines: [
            "如本政策有變更，會隨應用更新一併更新本頁。",
            "如有疑問，請發郵件至 support@nianqing.net。",
        ]),
    ]

    var body: some View {
        List {
            ForEach(Self.sections) { s in
                Section {
                    ForEach(s.lines, id: \.self) { t in
                        Text(HelpText.indent + t).font(.subheadline)
                    }
                } header: { Text(s.title) }
            }
        }
        .navigationTitle("隱私政策")
    }
}

/// 開源許可全文（MIT 等許可要求隨軟件附上版權聲明和許可聲明）
struct LicensesView: View {
    /// BSD 2-Clause 條款正文（holder = 免責句中的權利人稱呼）
    static func bsd2(_ holder: String) -> String {
        """
Redistribution and use in source and binary forms, with or without modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice, this list of conditions and the following disclaimer in the documentation and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY \(holder.uppercased()) AND CONTRIBUTORS "AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL \(holder.uppercased()) OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
"""
    }
    static let mit = """
Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the "Software"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE.
"""
    struct Item: Identifiable { let title: String; let use: String; let text: String; var id: String { title } }
    static let items: [Item] = [
        // 念青倉頡（2026-11-26）：倉頡碼表、速成字頻、打繁出簡
        Item(title: "Cangjie5 倉頡五代碼表（Jackchows/Cangjie5）", use: "倉頡、速成碼表（data/cangjie，香港字序）", text:
         """
MIT License

Copyright (c) 2025 朱邦復（發明）/倉頡之友·馬來西亞（修訂）/倉頡五代補完計劃（修訂）

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""),
        Item(title: "小麥注音輸入法（McBopomofo）", use: "速成同碼字排序；注音讀音、字頻及整詞讀音", text:
         """
MIT License

Copyright (c) 2011-2026 Mengjuei Hsieh et al.

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files (the "Software"), to deal
in the Software without restriction, including without limitation the rights
to use, copy, modify, merge, publish, distribute, sublicense, and/or sell
copies of the Software, and to permit persons to whom the Software is
furnished to do so, subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
"""),
        Item(title: "OpenCC 開放中文轉換（BYVoid/OpenCC）", use: "簡繁轉換（TSCharacters、TSPhrases、STCharacters、STPhrases 繁簡字詞表，未修改）；生成數據時的簡繁轉換（s2hk、s2t）與簡化字判定（STCharacters、HKVariants、TWVariants，不隨 App 發佈）", text:
         "Copyright (c) 2010-2026 Carbo Kuo and OpenCC contributors\n\nLicensed under the Apache License, Version 2.0.\n\n" + """
Apache License
Version 2.0, January 2004
http://www.apache.org/licenses/

TERMS AND CONDITIONS FOR USE, REPRODUCTION, AND DISTRIBUTION

1. Definitions.

"License" shall mean the terms and conditions for use, reproduction, and distribution as defined by Sections 1 through 9 of this document.

"Licensor" shall mean the copyright owner or entity authorized by the copyright owner that is granting the License.

"Legal Entity" shall mean the union of the acting entity and all other entities that control, are controlled by, or are under common control with that entity. For the purposes of this definition, "control" means (i) the power, direct or indirect, to cause the direction or management of such entity, whether by contract or otherwise, or (ii) ownership of fifty percent (50%) or more of the outstanding shares, or (iii) beneficial ownership of such entity.

"You" (or "Your") shall mean an individual or Legal Entity exercising permissions granted by this License.

"Source" form shall mean the preferred form for making modifications, including but not limited to software source code, documentation source, and configuration files.

"Object" form shall mean any form resulting from mechanical transformation or translation of a Source form, including but not limited to compiled object code, generated documentation, and conversions to other media types.

"Work" shall mean the work of authorship, whether in Source or Object form, made available under the License, as indicated by a copyright notice that is included in or attached to the work (an example is provided in the Appendix below).

"Derivative Works" shall mean any work, whether in Source or Object form, that is based on (or derived from) the Work and for which the editorial revisions, annotations, elaborations, or other modifications represent, as a whole, an original work of authorship. For the purposes of this License, Derivative Works shall not include works that remain separable from, or merely link (or bind by name) to the interfaces of, the Work and Derivative Works thereof.

"Contribution" shall mean any work of authorship, including the original version of the Work and any modifications or additions to that Work or Derivative Works thereof, that is intentionally submitted to Licensor for inclusion in the Work by the copyright owner or by an individual or Legal Entity authorized to submit on behalf of the copyright owner. For the purposes of this definition, "submitted" means any form of electronic, verbal, or written communication sent to the Licensor or its representatives, including but not limited to communication on electronic mailing lists, source code control systems, and issue tracking systems that are managed by, or on behalf of, the Licensor for the purpose of discussing and improving the Work, but excluding communication that is conspicuously marked or otherwise designated in writing by the copyright owner as "Not a Contribution."

"Contributor" shall mean Licensor and any individual or Legal Entity on behalf of whom a Contribution has been received by Licensor and subsequently incorporated within the Work.

2. Grant of Copyright License. Subject to the terms and conditions of this License, each Contributor hereby grants to You a perpetual, worldwide, non-exclusive, no-charge, royalty-free, irrevocable copyright license to reproduce, prepare Derivative Works of, publicly display, publicly perform, sublicense, and distribute the Work and such Derivative Works in Source or Object form.

3. Grant of Patent License. Subject to the terms and conditions of this License, each Contributor hereby grants to You a perpetual, worldwide, non-exclusive, no-charge, royalty-free, irrevocable (except as stated in this section) patent license to make, have made, use, offer to sell, sell, import, and otherwise transfer the Work, where such license applies only to those patent claims licensable by such Contributor that are necessarily infringed by their Contribution(s) alone or by combination of their Contribution(s) with the Work to which such Contribution(s) was submitted. If You institute patent litigation against any entity (including a cross-claim or counterclaim in a lawsuit) alleging that the Work or a Contribution incorporated within the Work constitutes direct or contributory patent infringement, then any patent licenses granted to You under this License for that Work shall terminate as of the date such litigation is filed.

4. Redistribution. You may reproduce and distribute copies of the Work or Derivative Works thereof in any medium, with or without modifications, and in Source or Object form, provided that You meet the following conditions:

   1. You must give any other recipients of the Work or Derivative Works a copy of this License; and

   2. You must cause any modified files to carry prominent notices stating that You changed the files; and

   3. You must retain, in the Source form of any Derivative Works that You distribute, all copyright, patent, trademark, and attribution notices from the Source form of the Work, excluding those notices that do not pertain to any part of the Derivative Works; and

   4. If the Work includes a "NOTICE" text file as part of its distribution, then any Derivative Works that You distribute must include a readable copy of the attribution notices contained within such NOTICE file, excluding those notices that do not pertain to any part of the Derivative Works, in at least one of the following places: within a NOTICE text file distributed as part of the Derivative Works; within the Source form or documentation, if provided along with the Derivative Works; or, within a display generated by the Derivative Works, if and wherever such third-party notices normally appear. The contents of the NOTICE file are for informational purposes only and do not modify the License. You may add Your own attribution notices within Derivative Works that You distribute, alongside or as an addendum to the NOTICE text from the Work, provided that such additional attribution notices cannot be construed as modifying the License.

You may add Your own copyright statement to Your modifications and may provide additional or different license terms and conditions for use, reproduction, or distribution of Your modifications, or for any such Derivative Works as a whole, provided Your use, reproduction, and distribution of the Work otherwise complies with the conditions stated in this License.

5. Submission of Contributions. Unless You explicitly state otherwise, any Contribution intentionally submitted for inclusion in the Work by You to the Licensor shall be under the terms and conditions of this License, without any additional terms or conditions. Notwithstanding the above, nothing herein shall supersede or modify the terms of any separate license agreement you may have executed with Licensor regarding such Contributions.

6. Trademarks. This License does not grant permission to use the trade names, trademarks, service marks, or product names of the Licensor, except as required for reasonable and customary use in describing the origin of the Work and reproducing the content of the NOTICE file.

7. Disclaimer of Warranty. Unless required by applicable law or agreed to in writing, Licensor provides the Work (and each Contributor provides its Contributions) on an "AS IS" BASIS, WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied, including, without limitation, any warranties or conditions of TITLE, NON-INFRINGEMENT, MERCHANTABILITY, or FITNESS FOR A PARTICULAR PURPOSE. You are solely responsible for determining the appropriateness of using or redistributing the Work and assume any risks associated with Your exercise of permissions under this License.

8. Limitation of Liability. In no event and under no legal theory, whether in tort (including negligence), contract, or otherwise, unless required by applicable law (such as deliberate and grossly negligent acts) or agreed to in writing, shall any Contributor be liable to You for damages, including any direct, indirect, special, incidental, or consequential damages of any character arising as a result of this License or out of the use or inability to use the Work (including but not limited to damages for loss of goodwill, work stoppage, computer failure or malfunction, or any and all other commercial damages or losses), even if such Contributor has been advised of the possibility of such damages.

9. Accepting Warranty or Additional Liability. While redistributing the Work or Derivative Works thereof, You may choose to offer, and charge a fee for, acceptance of support, warranty, indemnity, or other liability obligations and/or rights consistent with this License. However, in accepting such obligations, You may act only on Your own behalf and on Your sole responsibility, not on behalf of any other Contributor, and only if You agree to indemnify, defend, and hold each Contributor harmless for any liability incurred by, or claims asserted against, such Contributor by reason of your accepting any such warranty or additional liability.

END OF TERMS AND CONDITIONS
"""),
        Item(title: "Cangjie3-Plus 倉頡三代碼表（Arthurmcarthur/Cangjie3-Plus）", use: "倉頡三代碼表（data/cangjie/cj3.txt）", text:
         "MIT License\n\nCopyright (c) 2025 朱邦復（發明）/倉頡之友·馬來西亞（修訂）/倉頡三代補完計劃（修訂）\n\n" + mit),
        // 批次 B（2026-11-28）：libtabe 換成授權原文（data/mcbpmf/LICENSE-libtabe.txt，COPYING.libtabe），不再套 BSD-2 範本
        Item(title: "libtabe（TaBE Project）", use: "注音詞條及詞頻（經小麥注音輸入法收錄）", text:
         """
Copyright (c) 1999 TaBE Project.
Copyright (c) 1999 Pai-Hsiang Hsiao.
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:

. Redistributions of source code must retain the above copyright
  notice, this list of conditions and the following disclaimer.
. Redistributions in binary form must reproduce the above copyright
  notice, this list of conditions and the following disclaimer in
  the documentation and/or other materials provided with the
  distribution.
. Neither the name of the TaBE Project nor the names of its
  contributors may be used to endorse or promote products derived
  from this software without specific prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS
FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE
REGENTS OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT,
INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT,
STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED
OF THE POSSIBILITY OF SUCH DAMAGE.

Copyright (c) 1999 Computer Systems and Communication Lab,
Institute of Information Science, Academia Sinica. All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions
are met:

. Redistributions of source code must retain the above copyright
  notice, this list of conditions and the following disclaimer.
. Redistributions in binary form must reproduce the above copyright
  notice, this list of conditions and the following disclaimer in
  the documentation and/or other materials provided with the
  distribution.
. Neither the name of the Computer Systems and Communication Lab
  nor the names of its contributors may be used to endorse or
  promote products derived from this software without specific
  prior written permission.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS
"AS IS" AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT
LIMITED TO, THE IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS
FOR A PARTICULAR PURPOSE ARE DISCLAIMED. IN NO EVENT SHALL THE
REGENTS OR CONTRIBUTORS BE LIABLE FOR ANY DIRECT, INDIRECT,
INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL DAMAGES
(INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION)
HOWEVER CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT,
STRICT LIABILITY, OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE)
ARISING IN ANY WAY OUT OF THE USE OF THIS SOFTWARE, EVEN IF ADVISED
OF THE POSSIBILITY OF SUCH DAMAGE.

Copyright 1996 Chih-Hao Tsai @ Beckman Institute, University of Illinois
c-tsai4@uiuc.edu  http://casper.beckman.uiuc.edu/~c-tsai4
"""),
        Item(title: "phrase-pinyin-data（mozillazg）", use: "注音整詞讀音（拼音轉寫為注音，只取本詞庫的詞）", text:
         "MIT License\n\nCopyright (c) 2017 mozillazg\n\n" + mit),
        Item(title: "開放漢語詞典 / 開放粵語詞典（kaifangcidian.com）", use: "注音、粵拼整詞讀音（已轉寫及篩選）", text:
         "© 2013 開放詞典 kaifangcidian.com\n\n本 App 的注音及粵拼詞語讀音部分取自開放漢語詞典、開放粵語詞典，按 Creative Commons Attribution 3.0（CC BY 3.0）授權使用，已轉寫及篩選。\n\nhttps://creativecommons.org/licenses/by/3.0/"),
        Item(title: "rime-cantonese 粵語拼音方案（CanCLID）", use: "粵拼讀音、詞頻與字頻（同音字排序）及粵語詞（併入共用詞庫）", text:
         "© 粵語計算語言學基礎建設組 CanCLID 及 rime-cantonese 貢獻者\n\nhttps://github.com/rime/rime-cantonese\n\n按 Creative Commons Attribution 4.0 International（CC BY 4.0）授權使用。變更：只收本 App 共用字集 / 詞庫的字詞，重新排序及編碼；未改動讀音本身。不使用 ODbL 授權的 maps 檔案。\n\nhttps://creativecommons.org/licenses/by/4.0/"),
        Item(title: "ToJyutping（CanCLID）", use: "粵拼整詞讀音（data/jyutping/LICENSE-ToJyutping 原文）", text:
         """
BSD 2-Clause License

Copyright (c) 2024 Cantonese Computational Linguistics Infrastructure Development Workgroup
All rights reserved.

Redistribution and use in source and binary forms, with or without
modification, are permitted provided that the following conditions are met:

1. Redistributions of source code must retain the above copyright notice, this
   list of conditions and the following disclaimer.

2. Redistributions in binary form must reproduce the above copyright notice,
   this list of conditions and the following disclaimer in the documentation
   and/or other materials provided with the distribution.

THIS SOFTWARE IS PROVIDED BY THE COPYRIGHT HOLDERS AND CONTRIBUTORS "AS IS"
AND ANY EXPRESS OR IMPLIED WARRANTIES, INCLUDING, BUT NOT LIMITED TO, THE
IMPLIED WARRANTIES OF MERCHANTABILITY AND FITNESS FOR A PARTICULAR PURPOSE ARE
DISCLAIMED. IN NO EVENT SHALL THE COPYRIGHT HOLDER OR CONTRIBUTORS BE LIABLE
FOR ANY DIRECT, INDIRECT, INCIDENTAL, SPECIAL, EXEMPLARY, OR CONSEQUENTIAL
DAMAGES (INCLUDING, BUT NOT LIMITED TO, PROCUREMENT OF SUBSTITUTE GOODS OR
SERVICES; LOSS OF USE, DATA, OR PROFITS; OR BUSINESS INTERRUPTION) HOWEVER
CAUSED AND ON ANY THEORY OF LIABILITY, WHETHER IN CONTRACT, STRICT LIABILITY,
OR TORT (INCLUDING NEGLIGENCE OR OTHERWISE) ARISING IN ANY WAY OUT OF THE USE
OF THIS SOFTWARE, EVEN IF ADVISED OF THE POSSIBILITY OF SUCH DAMAGE.
"""),
        Item(title: "HKCanCor 香港粵語語料庫（Luke & Wong 2015）", use: "粵拼整詞讀音（每詞取語料中最常見讀音）", text:
         "Luke, Kang-Kwong and May L.Y. Wong. 2015. The Hong Kong Cantonese Corpus: Design and Uses. Journal of Chinese Linguistics.\n\n按 Creative Commons Attribution 4.0 International（CC BY 4.0）授權使用，經 PyCantonese 讀取，已篩選。\n\nhttps://creativecommons.org/licenses/by/4.0/"),
        Item(title: "粵典 words.hk 詞表", use: "粵拼整詞讀音（只用詞表及讀音，未用釋義 / 例句）", text:
         "粵典 words.hk 詞表 wordslist（Data License: public domain）\n\nhttps://words.hk/faiman/analysis/wordslist/"),
        Item(title: "jieba 分詞詞典（Sun Junyi）", use: "共用猜詞庫的詞語來源之一（經篩選並轉為香港繁體；data/猜词词表许可.txt）", text:
         "The MIT License (MIT)\n\nCopyright (c) 2013 Sun Junyi\n\n" + mit),
        Item(title: "THUOCL 清華大學開放中文詞庫（THUNLP）", use: "共用猜詞庫的詞語來源之一（經篩選並轉為香港繁體；data/猜词词表许可.txt）", text:
         "MIT License\n\nCopyright (c) 2018 THUNLP\n\n" + mit),
        Item(title: "AGID（Kevin Atkinson）", use: "英文單詞補全的詞形變化", text:
         """
Copyright 2000 by Kevin Atkinson

Permission to use, copy, modify, distribute and sell this database, the associated scripts, the output created form the scripts and its documentation for any purpose is hereby granted without fee, provided that the above copyright notice appears in all copies and that both that copyright notice and this permission notice appear in supporting documentation. Kevin Atkinson makes no representations about the suitability of this array for any purpose. It is provided "as is" without express or implied warranty.

AGID uses the WordNet database:

WordNet 1.6 Copyright 1997 by Princeton University. All rights reserved.

Permission to use, copy, modify and distribute this software and database and its documentation for any purpose and without fee or royalty is hereby granted, provided that you agree to comply with the following copyright notice and statements, including the disclaimer, and that the same appear on ALL copies of the software, database and documentation, including modifications that you make for internal use or for distribution.

THIS SOFTWARE AND DATABASE IS PROVIDED "AS IS" AND PRINCETON UNIVERSITY MAKES NO REPRESENTATIONS OR WARRANTIES, EXPRESS OR IMPLIED. BY WAY OF EXAMPLE, BUT NOT LIMITATION, PRINCETON UNIVERSITY MAKES NO REPRESENTATIONS OR WARRANTIES OF MERCHANTABILITY OR FITNESS FOR ANY PARTICULAR PURPOSE OR THAT THE USE OF THE LICENSED SOFTWARE, DATABASE OR DOCUMENTATION WILL NOT INFRINGE ANY THIRD PARTY PATENTS, COPYRIGHTS, TRADEMARKS OR OTHER RIGHTS.

The name of Princeton University or Princeton may not be used in advertising or publicity pertaining to distribution of the software and/or database. Title to copyright in this software, database and any associated documentation shall at all times remain with Princeton University and LICENSEE agrees to preserve same.
"""),
        Item(title: "12dicts（Alan Beale）", use: "英文單詞補全的詞表", text: "12dicts by Alan Beale is in the public domain."),
        // 批次 B（2026-11-28）：只用來核對、未收入 App 的資料（data/ 各 來源.txt 所列），一併說明
        Item(title: "參考資料（未收入本 App）", use: "只用於核對或判斷，App 內不含其任何內容", text:
         "以下資料只在整理數據時用作核對或參考，本 App 未複製、未收入其任何字詞、編碼或數值：\n\n· 倉頡五代多碼字的造詞取碼：以 rime-cangjie（rime/rime-cangjie）、fcitx5-table-extra 核對 Cangjie5 碼表內已有的編碼，只決定取哪一個。\n· 倉頡三代多碼字的主碼：以八份倉頡三代單字表核對 Cangjie3-Plus 已有的編碼。\n· 猜詞詞表：wordfreq（rspeer/wordfreq）只用作「是否成詞」的判斷與排序參考。"),
        // 1.0.1：表情候選的中文關鍵詞（Unicode CLDR 49，annotations / annotationsDerived 的 zh、zh_Hant；表情列表另取自 Unicode emoji-test.txt 14.0）
        Item(title: "Unicode CLDR 49（Unicode, Inc.）", use: "候選欄顯示表情所用的中文表情名稱與關鍵詞；表情面板的表情列表（Unicode emoji-test.txt）", text:
         """
COPYRIGHT AND PERMISSION NOTICE

Copyright © 2001–2026 Unicode, Inc.

Unicode Technical Standard #35, Unicode Locale Data Markup Language
(LDML) made available in this repository is protected by copyright, and
permission must be obtained from Unicode, Inc. prior to any
reproduction, modification, or other use not permitted by the Unicode
Terms of Use <https://www.unicode.org/copyright.html>. Specifically, you
may make copies of this publication and may annotate and translate it
solely for personal or internal business purposes and not for public
distribution, provided that any such permitted copies and modifications
fully reproduce all copyright and other legal notices contained in the
original. You may not make copies of or modifications to this
publication for public distribution, or incorporate it in whole or in
part into any product or publication without the express written
permission of Unicode. Notwithstanding the foregoing, you may within
this repository provide comments and propose changes to this standard
and may make copies/forks solely for such purposes provided that you
reproduce this copyright notice and these terms of use in any such
copy/fork.

All other content in this repo is released under UNICODE LICENSE V3

NOTICE TO USER: Carefully read the following legal agreement. BY
DOWNLOADING, INSTALLING, COPYING OR OTHERWISE USING DATA FILES, AND/OR
SOFTWARE, YOU UNEQUIVOCALLY ACCEPT, AND AGREE TO BE BOUND BY, ALL OF THE
TERMS AND CONDITIONS OF THIS AGREEMENT. IF YOU DO NOT AGREE, DO NOT
DOWNLOAD, INSTALL, COPY, DISTRIBUTE OR USE THE DATA FILES OR SOFTWARE.

Permission is hereby granted, free of charge, to any person obtaining a
copy of data files and any associated documentation (the "Data Files") or
software and any associated documentation (the "Software") to deal in the
Data Files or Software without restriction, including without limitation
the rights to use, copy, modify, merge, publish, distribute, and/or sell
copies of the Data Files or Software, and to permit persons to whom the
Data Files or Software are furnished to do so, provided that either (a)
this copyright and permission notice appear with all copies of the Data
Files or Software, or (b) this copyright and permission notice appear in
associated Documentation.

THE DATA FILES AND SOFTWARE ARE PROVIDED "AS IS", WITHOUT WARRANTY OF ANY
KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF
MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT OF
THIRD PARTY RIGHTS.

IN NO EVENT SHALL THE COPYRIGHT HOLDER OR HOLDERS INCLUDED IN THIS NOTICE
BE LIABLE FOR ANY CLAIM, OR ANY SPECIAL INDIRECT OR CONSEQUENTIAL DAMAGES,
OR ANY DAMAGES WHATSOEVER RESULTING FROM LOSS OF USE, DATA OR PROFITS,
WHETHER IN AN ACTION OF CONTRACT, NEGLIGENCE OR OTHER TORTIOUS ACTION,
ARISING OUT OF OR IN CONNECTION WITH THE USE OR PERFORMANCE OF THE DATA
FILES OR SOFTWARE.

Except as contained in this notice, the name of a copyright holder shall
not be used in advertising or otherwise to promote the sale, use or other
dealings in these Data Files or Software without prior written
authorization of the copyright holder.

SPDX-License-Identifier: Unicode-3.0
"""),
    ]

    var body: some View {
        List {
            Section {
                Text(HelpText.indent + "念青輸入法使用了以下第三方數據，按各自的許可附上版權聲明及許可原文（CC BY 授權者附出處、改動說明及許可連結）。碼表與程式本身不在這些許可範圍內。")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            ForEach(Self.items) { it in
                Section {
                    Text(it.use).font(.footnote).foregroundStyle(.secondary)
                    Text(it.text).font(.system(.caption, design: .monospaced)).textSelection(.enabled)
                } header: { Text(it.title) }
            }
        }
        .navigationTitle("開源許可與版權聲明")
    }
}

/// 2026-12-06：「鍵盤啟動記錄」頁（診斷用）——顯示鍵盤寫在 App Group 裏的 nq_startlog.txt（StartupLog.swift），
/// 可複製、分享（發給開發者）、清空。記錄只有鍵盤啟動 / 出現 / 消失的時間、內存、高度，沒有打過的字。
struct StartupLogView: View {
    /// build-81：不在 init 裏同步讀文件（@State 的初值表達式每次重建 View 都會跑）；進頁後在後台讀，主線程只拿結果
    @State private var text = ""
    /// 顯示用的最後 300 行，一行一個 Text（List 懶加載）。build-80 以前是一整塊 400 行的 Text + textSelection，
    /// 記錄變長（心跳每 0.5 秒一行，文件到 96KB）後打開頁面要排好幾秒
    @State private var lines: [String] = []
    @State private var loading = true
    @State private var sharing = false
    @State private var copied = false
    /// build-79：極簡鍵盤（診斷）開關，寫 App Group（StartupLog.minimalKey），預設關
    @State private var minimal = StartupLog.minimalEnabled
    /// build-84：極簡鍵盤高度對照
    @State private var hmode = StartupLog.minimalHeightMode
    var body: some View {
        List {
            Section {
                Toggle("極簡鍵盤（診斷）", isOn: $minimal)
                    .onChange(of: minimal) { v in StartupLog.minimalEnabled = v }
                if minimal {
                    Picker("極簡鍵盤高度", selection: $hmode) {
                        Text("固定約束").tag(0)
                        Text("不加約束").tag(1)
                        Text("自適應").tag(2)
                        Text("999 優先級").tag(3)
                    }
                    .onChange(of: hmode) { v in StartupLog.minimalHeightMode = v }
                }
            } footer: {
                Text("開啟後，念青輸入法彈出時只顯示一塊空白鍵盤和「切換鍵盤」按鈕：不載入碼表、詞庫、皮膚和學習記錄，不讀取輸入框和剪貼板，只寫啟動記錄。用來判斷某個 App 裏鍵盤卡住是不是鍵盤本身引起的。需開啟「允許完全取用」才生效；關掉同一個 App 再打開輸入框即可換成極簡鍵盤。診斷完請關閉，恢復正常打字。")
            }
            Section {
                Text("記錄鍵盤每次啟動、出現、收起的時間、內存和高度，用來排查鍵盤卡住、彈不出來等問題。不含任何輸入的文字。鍵盤需開啟「允許完全取用」才會寫到這裏。")
                    .font(.footnote).foregroundStyle(.secondary)
                HStack {
                    Button("刷新") { copied = false; Task { await load() } }
                    Spacer()
                    Button(copied ? "已複製" : "複製全部") { UIPasteboard.general.string = text; copied = true }
                        .disabled(text.isEmpty)
                    Spacer()
                    Button("分享") { sharing = true }.disabled(text.isEmpty)
                    Spacer()
                    Button("清空", role: .destructive) { StartupLog.clear(); text = ""; lines = [] }
                }
                .buttonStyle(.borderless)
            }
            Section {
                if loading {
                    Text("正在讀取…").foregroundStyle(.secondary)
                } else if text.isEmpty {
                    Text("還沒有記錄。請確認已開啟「允許完全取用」，然後用一次鍵盤再回來刷新。").foregroundStyle(.secondary)
                } else {
                    ForEach(Array(lines.enumerated()), id: \.offset) { _, l in
                        Text(l).font(.system(.caption2, design: .monospaced))
                    }
                }
            } footer: {
                if !loading && !text.isEmpty { Text("只顯示最後 300 行；「複製全部」「分享」是整份記錄。") }
            }
        }
        .navigationTitle("鍵盤啟動記錄")
        .task { await load() }
        .sheet(isPresented: $sharing) { ActivitySheet(items: [text]) }
    }
    /// 後台讀文件、切最後 300 行，回主線程一次性賦值
    private func load() async {
        let (t, ls) = await Task.detached(priority: .userInitiated) { () -> (String, [String]) in
            let t = StartupLog.read()
            return (t, t.split(separator: "\n", omittingEmptySubsequences: true).suffix(300).map(String.init))
        }.value
        await MainActor.run { text = t; lines = ls; loading = false }
    }
}

/// ActivitySheet（系統分享面板）在 App/Purchase.swift（念青倉頡已有，同五筆這裏那份）

/// build-49（用户 2026-11-07 18:38）：「查看示例詞庫」頁——列出 SampleDict.words 全部詞條（左列詞、右列編碼，編碼等寬字體右對齊），可滾動。
/// 只讀，不改詞庫內容。放在 enum SampleDict 前面：tools/test/sample/extract.py 從 enum SampleDict 取到文件末尾（只能是 Foundation 代碼）。
struct SampleDictView: View {
    var body: some View {
        List {
            Section {
                ForEach(Array(SampleDict.words.enumerated()), id: \.offset) { _, w in
                    HStack(alignment: .firstTextBaseline, spacing: 12) {
                        Text(w.0)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(w.1)
                            .font(.system(.body, design: .monospaced))
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                // 一號詞庫可改名（build-49）：用現在的名字；預設 = “導入到一號詞庫，在「碼表」中選擇「一號詞庫」並開啟“允許完全訪問”後可用。”
                let n = NqTable.label(SampleDict.slot)
                Text("導入到\(n)，在「碼表」中選擇「\(n)」並開啟「允許完全取用」後可用。")
                    .textCase(nil)
            } footer: {
                Text("共 \(SampleDict.words.count) 條，編碼均為五個小寫字母（倉頡碼）。")
            }
        }
        .navigationTitle("示例詞庫")
    }
}

/// 示例詞庫（2026-11-28 換成倉頡五代碼；23 條：自寫詞、古詩詞、中英數字混合詞；全部五個小寫字母編碼，五碼定長詞庫）。
/// 主測試碼 qqqqa～qqqqd 是內置倉頡碼表（Keyboard/NqCj5.MB）的空碼；其餘按倉頡詞組取碼規則（只取漢字，四字以上 AaBzCaYzZz），
/// 也都是 NqCj5.MB 的空碼（不與內置字詞衝突；lint build-48 與 tools/test/sample 查）。不用萬能鍵 z。
/// 按普通 TXT 導入同一條路（ImportDict.parse / save），導入到一號詞庫。
enum SampleDict {
    static let slot = 1
    static let text = """
# 倉頡示例詞庫（導入到一號詞庫；在設定「碼表」中選擇「一號詞庫」後可用）
測試導入\tqqqqa
倉頡示例\tqqqqb
示例詞庫\tqqqqc
導入成功\tqqqqd
但願人長久，千里共嬋娟\tocojb
海上生明月，天涯共此時\temhpi
舉杯邀明月，對影成三人\thfymo
金風玉露一相逢，便勝卻人間無數\tcimfk
兩情若是久長時，又豈在朝朝暮暮\tmbtaa
有朋自遠方來，不亦樂乎\tkbhdd
晚來天欲雪，能飲一杯無\taomff
綠蟻新醅酒，紅泥小火爐\tviyft
明月幾時有，把酒問青天\tabvbk
春花秋月何時了\tqphin
人生得意須盡歡\tomhto
勸君更盡一杯酒\ttrmfw
海內存知己，天涯若比鄰\tebkpl
繁體輸入法iOS版\totjie
卡拉OK房\tyyqts
AI繪畫作品\tvmosr
3D打印模型\tqldkg
5G流動網絡\tesvvr
家居WiFi密碼\tjrjuf
"""
    static let words = [
        ("測試導入", "qqqqa"),
        ("倉頡示例", "qqqqb"),
        ("示例詞庫", "qqqqc"),
        ("導入成功", "qqqqd"),
        ("但願人長久，千里共嬋娟", "ocojb"),
        ("海上生明月，天涯共此時", "emhpi"),
        ("舉杯邀明月，對影成三人", "hfymo"),
        ("金風玉露一相逢，便勝卻人間無數", "cimfk"),
        ("兩情若是久長時，又豈在朝朝暮暮", "mbtaa"),
        ("有朋自遠方來，不亦樂乎", "kbhdd"),
        ("晚來天欲雪，能飲一杯無", "aomff"),
        ("綠蟻新醅酒，紅泥小火爐", "viyft"),
        ("明月幾時有，把酒問青天", "abvbk"),
        ("春花秋月何時了", "qphin"),
        ("人生得意須盡歡", "omhto"),
        ("勸君更盡一杯酒", "trmfw"),
        ("海內存知己，天涯若比鄰", "ebkpl"),
        ("繁體輸入法iOS版", "otjie"),
        ("卡拉OK房", "yyqts"),
        ("AI繪畫作品", "vmosr"),
        ("3D打印模型", "qldkg"),
        ("5G流動網絡", "esvvr"),
        ("家居WiFi密碼", "jrjuf")
    ]
}
