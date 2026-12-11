import AppKit

/// 新建文件的模板
struct FinderTemplate: Equatable {
    /// 内置模板是 "builtin.txt"；自定义模板是 "file.<文件名>"
    let id: String
    /// 菜单里显示的名字
    let title: String
    /// 新文件的名字（重名时自动加序号）
    let fileName: String
    /// 自定义模板文件；内置模板为 nil，内容由代码生成
    let file: URL?

    var ext: String { (fileName as NSString).pathExtension }
}

/// 内置几种常用格式 + 用户放进模板目录的文件
enum FinderTemplates {
    static let builtins: [FinderTemplate] = [
        ("txt", "文本文件"), ("md", "Markdown"), ("rtf", "RTF 富文本"), ("docx", "Word 文档"), ("xlsx", "Excel 表格"),
    ].map { FinderTemplate(id: "builtin.\($0.0)", title: $0.1, fileName: "未命名.\($0.0)", file: nil) }

    /// 自定义模板目录：放进来的文件都会出现在「新建文件 ▸」里
    static var folder: URL {
        FileManager.default.homeDirectoryForCurrentUser
            .appendingPathComponent("Library/Application Support/xTools/finder-templates", isDirectory: true)
    }

    /// 模板目录里的文件（跳过隐藏文件），按名字排序；名字和后缀都跟着模板文件走
    static func custom(in folder: URL = folder) -> [FinderTemplate] {
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil,
                                                                  options: [.skipsHiddenFiles])) ?? []
        return files.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .map { FinderTemplate(id: "file.\($0.lastPathComponent)", title: $0.deletingPathExtension().lastPathComponent,
                                  fileName: $0.lastPathComponent, file: $0) }
    }

    /// 在 directory 里用模板新建文件，返回新文件的位置
    static func create(_ template: FinderTemplate, in directory: URL) throws -> URL {
        let target = FileOps.uniqueURL(for: template.fileName, in: directory,
                                       keepExtension: !(template.file.map(FileOps.isDirectory) ?? false))
        if let file = template.file {
            try FileManager.default.copyItem(at: file, to: target)
        } else {
            try writeBuiltin(ext: template.ext, to: target)
        }
        return target
    }

    /// 生成内置格式的空文件
    static func writeBuiltin(ext: String, to url: URL) throws {
        let empty = NSAttributedString(string: "")
        switch ext {
        case "rtf":
            try empty.data(from: NSRange(location: 0, length: 0), documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf])
                .write(to: url)
        case "docx":
            // 系统自带 Word 格式的写出（和“文本编辑”存成 .docx 一样）
            try empty.data(from: NSRange(location: 0, length: 0),
                           documentAttributes: [.documentType: NSAttributedString.DocumentType.officeOpenXML])
                .write(to: url)
        case "xlsx":
            try writeEmptyXlsx(to: url)
        default:
            // txt、md 等纯文本：空文件
            try Data().write(to: url)
        }
    }

    /// 最小的空 Excel 文件：xlsx 是几个 XML 打成的 zip 包，用系统自带的 zip 命令打包
    private static func writeEmptyXlsx(to url: URL) throws {
        let parts: [(String, String)] = [
            ("[Content_Types].xml", """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">\
            <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>\
            <Default Extension="xml" ContentType="application/xml"/>\
            <Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>\
            <Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>\
            </Types>
            """),
            ("_rels/.rels", """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>\
            </Relationships>
            """),
            ("xl/workbook.xml", """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" \
            xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">\
            <sheets><sheet name="Sheet1" sheetId="1" r:id="rId1"/></sheets></workbook>
            """),
            ("xl/_rels/workbook.xml.rels", """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">\
            <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>\
            </Relationships>
            """),
            ("xl/worksheets/sheet1.xml", """
            <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
            <worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main"><sheetData/></worksheet>
            """),
        ]
        let manager = FileManager.default
        let work = manager.temporaryDirectory.appendingPathComponent("xtools-xlsx-\(UUID().uuidString)")
        defer { try? manager.removeItem(at: work) }
        for (path, text) in parts {
            let file = work.appendingPathComponent(path)
            try manager.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
            try Data(text.utf8).write(to: file)
        }
        let zipped = work.appendingPathComponent("out.xlsx")
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
        process.currentDirectoryURL = work
        // -X 不带扩展属性；-nw 不把 [Content_Types] 里的方括号当通配符；[Content_Types].xml 放第一个
        process.arguments = ["-X", "-q", "-nw", "-r", zipped.path] + parts.map(\.0)
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else { throw CocoaError(.fileWriteUnknown) }
        try manager.moveItem(at: zipped, to: url)
    }
}
