import AppKit
import PDFKit
import SQLForgeCore
import SwiftUI

/// Mostra il PDF che verrà stampato.
struct VistaPDF: NSViewRepresentable {
    let dati: Data

    func makeNSView(context: Context) -> PDFView {
        let vista = PDFView()
        vista.autoScales = true
        vista.displayMode = .singlePageContinuous
        vista.backgroundColor = NSColor(Colori.incavo)
        vista.setAccessibilityLabel("Anteprima di stampa")
        return vista
    }

    func updateNSView(_ vista: PDFView, context: Context) {
        guard context.coordinator.dati != dati else { return }
        context.coordinator.dati = dati
        vista.document = PDFDocument(data: dati)
        vista.autoScales = true
        vista.goToFirstPage(nil)
    }

    func makeCoordinator() -> Memoria { Memoria() }

    final class Memoria { var dati: Data? }
}

/// Stampa e salvataggio di un documento già impaginato.
@MainActor
enum Stampante {
    static func stampa(_ dati: Data, titolo: String) {
        guard let documento = PDFDocument(data: dati) else { return }
        let informazioni = (NSPrintInfo.shared.copy() as? NSPrintInfo) ?? NSPrintInfo()
        informazioni.topMargin = 0
        informazioni.bottomMargin = 0
        informazioni.leftMargin = 0
        informazioni.rightMargin = 0
        guard let operazione = documento.printOperation(for: informazioni, scalingMode: .pageScaleToFit, autoRotate: false)
        else { return }
        operazione.jobTitle = titolo
        operazione.showsPrintPanel = true
        operazione.showsProgressPanel = true
        if let finestra = NSApp.keyWindow {
            operazione.runModal(for: finestra, delegate: nil, didRun: nil, contextInfo: nil)
        } else {
            operazione.run()
        }
    }

    static func salva(_ dati: Data, nome: String) -> String? {
        let pannello = NSSavePanel()
        pannello.allowedContentTypes = [.pdf]
        pannello.nameFieldStringValue = nome + ".pdf"
        pannello.canCreateDirectories = true
        guard pannello.runModal() == .OK, let file = pannello.url else { return nil }
        do {
            try dati.write(to: file, options: .atomic)
            return nil
        } catch {
            return "Non riesco a salvare il PDF: \(error.localizedDescription)"
        }
    }
}

/// I due pulsanti finali di ogni stampa.
struct AzioniStampa: View {
    @EnvironmentObject private var modello: ModelloApp
    let dati: Data
    let documento: DocumentoStampa

    var body: some View {
        HStack(spacing: 10) {
            Button { modello.avviso = Stampante.salva(dati, nome: documento.nomeFile) } label: {
                Label("Salva come PDF", systemImage: "arrow.down.doc")
            }
            .buttonStyle(StilePulsante())
            Button { Stampante.stampa(dati, titolo: documento.titolo) } label: { Label("Stampa", systemImage: "printer") }
                .buttonStyle(StilePulsante(principale: true))
        }
        .fixedSize()
    }
}

/// Il titolo del documento accanto ai comandi: intero, oppure assente se non c'è posto.
struct TitoloDocumento: View {
    let titolo: String
    init(_ titolo: String) { self.titolo = titolo }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            Text(titolo).font(.titoloScheda).foregroundStyle(Colori.testo).fixedSize()
            Color.clear.frame(width: 0, height: 0)
        }
    }
}

/// Il foglio con l'anteprima, aperto dalle pagine che stampano un solo documento.
struct FoglioAnteprima: View {
    @EnvironmentObject private var modello: ModelloApp
    @Environment(\.dismiss) private var chiudi
    let documento: DocumentoStampa
    @State private var dati: Data?

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                TitoloDocumento(documento.titolo)
                Spacer()
                Button("Chiudi") { chiudi() }.keyboardShortcut(.cancelAction).buttonStyle(StilePulsante())
                if let dati { AzioniStampa(dati: dati, documento: documento) }
            }
            .padding(14)
            Divider()
            if let dati { VistaPDF(dati: dati) } else { ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity) }
        }
        .frame(width: 720, height: 640)
        .background(Colori.scheda)
        .mostraAvvisi(modello)
        .task {
            let pdf = ImpaginatoreStampa(documento).pdf()
            dati = pdf
            modello.inAnteprima = (pdf, documento.titolo)
        }
        .onDisappear { modello.inAnteprima = nil }
    }
}
