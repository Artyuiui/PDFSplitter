import SwiftUI
import PDFKit
import UniformTypeIdentifiers

// ใช้ Conditional Import เพื่อหลีกเลี่ยงข้อผิดพลาด "No such module 'UIKit'" บน macOS Native
#if canImport(UIKit)
import UIKit
#endif

// MARK: - 1. ENUM สำหรับสกุลไฟล์
enum ExportFormat: String, CaseIterable {
    case png = "PNG"
    case jpg = "JPG"
    case pdf = "PDF"

    var fileExtension: String {
        switch self {
        case .png: return "png"
        case .jpg: return "jpeg"
        case .pdf: return "pdf"
        }
    }
}

// MARK: - 2. ฟังก์ชันแยกและแปลง PDF (Core Logic)
func splitPDF(pdfURL: URL, format: ExportFormat) throws -> URL {
    guard let pdfDocument = PDFDocument(url: pdfURL), !pdfDocument.isLocked, pdfDocument.pageCount > 0 else {
        throw NSError(domain: "PDFSplitter", code: 1, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถเปิดไฟล์ PDF ได้"])
    }

    let fileManager = FileManager.default
    let pdfFileName = pdfURL.deletingPathExtension().lastPathComponent
    
    // แยกโฟลเดอร์ของแต่ละรอบเพื่อไม่ให้ผลลัพธ์เก่าถูกเขียนทับ
    let destinationFolderURL = fileManager.temporaryDirectory
        .appendingPathComponent("\(pdfFileName) แยกหน้า-\(format.rawValue)-\(UUID().uuidString)", isDirectory: true)
    try fileManager.createDirectory(at: destinationFolderURL, withIntermediateDirectories: false, attributes: nil)
    var didFinish = false
    defer {
        if !didFinish { try? fileManager.removeItem(at: destinationFolderURL) }
    }
    let writeError = NSError(domain: "PDFSplitter", code: 3, userInfo: [NSLocalizedDescriptionKey: "ไม่สามารถบันทึกผลลัพธ์ได้ครบทุกหน้า"])

    for pageNum in 0..<pdfDocument.pageCount {
        guard let pdfPage = pdfDocument.page(at: pageNum) else { throw writeError }
        
        let fileName = "\(pdfFileName)_Page_\(pageNum + 1)"
        let outputURL = destinationFolderURL.appendingPathComponent(fileName).appendingPathExtension(format.fileExtension)
        
        switch format {
        case .pdf:
            let singlePageDocument = PDFDocument()
            singlePageDocument.insert(pdfPage, at: 0)
            guard singlePageDocument.write(to: outputURL) else { throw writeError }
            
        case .png, .jpg:
            #if canImport(UIKit)
            // แปลงหน้าเป็นรูปภาพโดยใช้ UIGraphicsImageRenderer (สำหรับ iOS/iPadOS/Catalyst)
            let pdfPageSize = pdfPage.bounds(for: .mediaBox)
            let renderer = UIGraphicsImageRenderer(size: pdfPageSize.size)
            let image = renderer.image { ctx in
                UIColor.white.set()
                ctx.fill(pdfPageSize)
                ctx.cgContext.translateBy(x: 0.0, y: pdfPageSize.size.height)
                ctx.cgContext.scaleBy(x: 1.0, y: -1.0)
                pdfPage.draw(with: .mediaBox, to: ctx.cgContext)
            }

            var imageData: Data?
            if format == .png {
                imageData = image.pngData()
            } else if format == .jpg {
                imageData = image.jpegData(compressionQuality: 0.8)
            }
            
            guard let data = imageData else { throw writeError }
            try data.write(to: outputURL, options: .atomic)
            #else
            throw NSError(domain: "PDFSplitter", code: 2, userInfo: [NSLocalizedDescriptionKey: "ไม่รองรับการแปลงรูปภาพบนแพลตฟอร์มนี้"])
            #endif
        }
    }
    
    didFinish = true
    return destinationFolderURL
}

// MARK: - 3. SwiftUI Content View
struct ContentView: View {
    @State private var selectedFileURL: URL?
    @State private var selectedFormat: ExportFormat = .png
    @State private var isShowingFilePicker = false
    @State private var processingMessage: String? = nil
    @State private var isProcessing = false
    @State private var resultFolderURL: URL?
    @State private var isShowingShareSheet = false

    @Environment(\.colorScheme) var colorScheme
    
    var body: some View {
        VStack(spacing: 20) {

            VStack {
                // 2. ใช้ Ternary Operator เพื่อตรวจสอบธีมและเลือกรูปภาพ
                if colorScheme == .light {
                    Image("ArtLogoV2")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 250, height: 200)
                } else { // คือ .dark
                    Image("ArtLogoV1")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 250, height: 200)
                }
            }
            .padding(.top, -100) // **เพิ่มระยะห่างจากขอบด้านบน**
            .padding(.bottom, 10)
            
            Text("PDF Page Splitter by Arty")
                .font(.largeTitle)
            
            // 1. การเลือกไฟล์ PDF
            Button("เลือกไฟล์ PDF") {
                isShowingFilePicker = true
            }
            .fileImporter(
                isPresented: $isShowingFilePicker,
                allowedContentTypes: [.pdf],
                allowsMultipleSelection: false
            ) { result in
                do {
                    guard let fileURL = try result.get().first else { return }
                    if fileURL.startAccessingSecurityScopedResource() {
                        self.selectedFileURL = fileURL
                        self.processingMessage = "ไฟล์ที่เลือก: \(fileURL.lastPathComponent)"
                    } else {
                        self.processingMessage = "⚠️ ไม่สามารถเข้าถึงไฟล์ที่เลือกได้"
                    }
                } catch {
                    self.processingMessage = "เกิดข้อผิดพลาดในการเลือกไฟล์: \(error.localizedDescription)"
                }
            }
            
            Text(selectedFileURL?.lastPathComponent ?? "ยังไม่ได้เลือกไฟล์")
                .lineLimit(1)
                .font(.callout)
            
            Divider()
            
            // 2. การเลือกสกุลไฟล์
            Picker("เลือกสกุลไฟล์ผลลัพธ์", selection: $selectedFormat) {
                ForEach(ExportFormat.allCases, id: \.self) { format in
                    Text(format.rawValue).tag(format)
                }
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            
            // 3. ปุ่มดำเนินการ
            Button(action: startSplitting) {
                Text(isProcessing ? "กำลังดำเนินการ..." : "เริ่มแยกไฟล์")
            }
            .buttonStyle(.borderedProminent)
            .disabled(selectedFileURL == nil || isProcessing)
            
            // 4. สถานะและผลลัพธ์
            if let message = processingMessage {
                Text(message)
                    .foregroundColor(message.contains("สำเร็จ") ? .green : .red)
                    .multilineTextAlignment(.center)
            }
            
            // แก้ไข: ใช้ 'if' ธรรมดา เพื่อแก้ Warning "Value 'url' was defined but never used"
            if resultFolderURL != nil {
                Button("เปิด/แชร์ โฟลเดอร์ผลลัพธ์") {
                    isShowingShareSheet = true
                }
                .buttonStyle(.bordered)
            }
        }
        .padding(20)
        // 5. Share Sheet สำหรับแชร์โฟลเดอร์ผลลัพธ์
        .sheet(isPresented: $isShowingShareSheet) {
            ShareSheet(activityItems: [resultFolderURL!])
        }
    }
    
    // MARK: - เมธอดเริ่มต้นการทำงาน
    func startSplitting() {
        guard let pdfURL = selectedFileURL, let pdfDocument = PDFDocument(url: pdfURL) else { return }
        
        isProcessing = true
        processingMessage = "กำลังดำเนินการแยกไฟล์ \(pdfDocument.pageCount) หน้า..."
        resultFolderURL = nil
        
        Task { // รันใน Background
            do {
                let folderURL = try splitPDF(pdfURL: pdfURL, format: selectedFormat)
                
                await MainActor.run { // อัพเดท UI บน Main Thread
                    processingMessage = "✅ แยกไฟล์ \(pdfDocument.pageCount) หน้าสำเร็จ! บันทึกที่: \(folderURL.lastPathComponent)"
                    resultFolderURL = folderURL
                    isProcessing = false
                }
                
                pdfURL.stopAccessingSecurityScopedResource()
                
            } catch {
                await MainActor.run {
                    processingMessage = "❌ เกิดข้อผิดพลาด: \(error.localizedDescription)"
                    isProcessing = false
                }
                pdfURL.stopAccessingSecurityScopedResource()
            }
        }
    }
}

// MARK: - 4. UIViewControllerRepresentable สำหรับ Share Sheet (แก้ไข Warning API เก่าแล้ว)
#if canImport(UIKit)
struct ShareSheet: UIViewControllerRepresentable {
    var activityItems: [Any]

    func makeUIViewController(context: Context) -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: activityItems, applicationActivities: nil)
        
        if let popoverController = controller.popoverPresentationController {
            
            // ใช้ connectedScenes เพื่อหา Window ที่ใช้งานอยู่ (แก้ปัญหา Shared.windows และ Warning)
            if let window = UIApplication.shared.connectedScenes
                .filter({$0.activationState == .foregroundActive})
                .map({$0 as? UIWindowScene})
                .compactMap({$0})
                .first?.windows
                .filter({$0.isKeyWindow}).first {
                
                popoverController.sourceView = window.rootViewController?.view
                
                let sourceBounds = window.bounds
                popoverController.sourceRect = CGRect(
                    x: sourceBounds.width / 2,
                    y: sourceBounds.height / 2,
                    width: 0,
                    height: 0
                )
                
            }
            // ลบโค้ด Fallback ที่ทำให้เกิด Warning ออก
            
            popoverController.permittedArrowDirections = []
        }
        return controller
    }

    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
#endif

// MARK: - Preview (ใช้สำหรับ Xcode Preview)
#Preview {
    ContentView()
}
