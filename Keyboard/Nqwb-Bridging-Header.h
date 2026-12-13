// 让 Swift 能调用 C 写的输入引擎（Core 文件夹）
#import "nqcore.h"
// build-35：ImportDict.swift（两边都编译）用到的 .MB 读取
#import "nqmbimport.h"
// 2026-12-10 念青拼音 引擎（全拼 / 双拼 / 简拼 / 整句）
#import "nqpy.h"
