import AppKit
import SQLForgeCore
import SwiftUI

/// Come si scrive un valore a video: NULL, testo vuoto e zero devono sembrare tre cose diverse.
enum AspettoValore {
    static func testo(_ valore: ValoreSQL) -> String {
        if case .testo(let t) = valore, t.isEmpty { return "'' (testo vuoto)" }
        return valore.descrizione
    }

    static func particolare(_ valore: ValoreSQL) -> Bool {
        if case .testo(let t) = valore { return t.isEmpty }
        return valore.eNullo
    }
}

/// Una tabella piccola e ferma: risultati di riferimento e anteprime delle schede.
struct TabellaStatica: View {
    let tabella: Tabella
    var compatta = false
    var massimo = 60

    private var righe: ArraySlice<[ValoreSQL]> { tabella.righe.prefix(massimo) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ScrollView(.horizontal, showsIndicators: false) {
                Grid(alignment: .leading, horizontalSpacing: 0, verticalSpacing: 0) {
                    GridRow {
                        ForEach(Array(tabella.colonne.enumerated()), id: \.offset) { indice, nome in
                            cella(indice) { Text(nome).font(.system(size: compatta ? 11.5 : 13, weight: .semibold)) }
                        }
                    }
                    .background(Colori.testataTabella)
                    ForEach(Array(righe.enumerated()), id: \.offset) { numero, riga in
                        GridRow {
                            ForEach(Array(riga.enumerated()), id: \.offset) { indice, valore in
                                cella(indice) { ValoreView(valore: valore, dimensione: compatta ? 11.5 : 13) }
                            }
                        }
                        .background(numero.isMultiple(of: 2) ? Color.clear : Colori.rigaAlterna)
                        .overlay(alignment: .top) { Colori.bordo.frame(height: 0.5) }
                    }
                }
                .fixedSize()
                .background(Colori.scheda)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Colori.bordo))
                .textSelection(.enabled)
            }
            if tabella.righe.count > massimo {
                Text("Prime \(massimo) righe su \(tabella.righeTotali).").font(.didascalia).foregroundStyle(Colori.secondario)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Tabella con \(tabella.righeTotali == 1 ? "1 riga" : "\(tabella.righeTotali) righe") e "
                            + (tabella.colonne.count == 1 ? "1 colonna" : "\(tabella.colonne.count) colonne"))
    }

    private func numerica(_ colonna: Int) -> Bool {
        let valori = tabella.righe.compactMap { colonna < $0.count ? $0[colonna] : nil }.filter { !$0.eNullo }
        return !valori.isEmpty && valori.allSatisfy(\.eNumero)
    }

    /// La cella riempie la colonna, così lo sfondo della riga è continuo.
    private func cella<C: View>(_ colonna: Int, @ViewBuilder _ contenuto: () -> C) -> some View {
        contenuto()
            .lineLimit(1)
            .foregroundStyle(Colori.testo)
            .padding(.horizontal, compatta ? 8 : 12)
            .padding(.vertical, compatta ? 4 : 6)
            .frame(maxWidth: .infinity, alignment: numerica(colonna) ? .trailing : .leading)
    }
}

struct ValoreView: View {
    let valore: ValoreSQL
    var dimensione: CGFloat = 13

    var body: some View {
        if AspettoValore.particolare(valore) {
            Text(AspettoValore.testo(valore)).font(.system(size: dimensione)).italic().foregroundStyle(Colori.arancio)
        } else {
            Text(valore.descrizione).font(.system(size: dimensione).monospacedDigit())
        }
    }
}

/// Il risultato di una query, con tutte le righe conservate in memoria.
struct GrigliaRisultati: View {
    let tabella: Tabella
    /// Riempie lo spazio, come nel simulatore, invece di adattarsi al numero di righe.
    var elastica = false
    var righeVisibili = 12

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            TabellaAppKit(tabella: tabella)
                .frame(minHeight: elastica ? 90 : nil, maxHeight: elastica ? .infinity : nil)
                .frame(height: elastica ? nil : altezza)
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 6, style: .continuous).strokeBorder(Colori.bordo))
            Text(didascalia).font(.didascalia).foregroundStyle(Colori.secondario)
        }
    }

    private var altezza: CGFloat {
        let righe = CGFloat(min(max(tabella.righe.count, 1), righeVisibili))
        // Mezza riga in più fa capire che la tabella continua.
        let continua: CGFloat = tabella.righe.count > righeVisibili ? 0.5 : 0
        return TabellaAppKit.altezzaTestata + (righe + continua) * TabellaAppKit.altezzaRiga + 2
    }

    private var didascalia: String {
        let righe = tabella.righeTotali == 1 ? "1 riga" : "\(tabella.righeTotali.formatted()) righe"
        let colonne = tabella.colonne.count == 1 ? "1 colonna" : "\(tabella.colonne.count) colonne"
        let base = "\(righe), \(colonne)"
        return tabella.troncata ? base + ". Qui vedi le prime \(tabella.righe.count.formatted())." : base
    }
}

private struct TabellaAppKit: NSViewRepresentable {
    static let altezzaRiga: CGFloat = 25
    static let altezzaTestata: CGFloat = 28

    let tabella: Tabella

    func makeCoordinator() -> Coordinatore { Coordinatore() }

    func makeNSView(context: Context) -> NSScrollView {
        let vista = VistaTabella()
        vista.coordinatore = context.coordinator
        vista.dataSource = context.coordinator
        vista.delegate = context.coordinator
        vista.usesAlternatingRowBackgroundColors = false
        vista.backgroundColor = NSColor(Colori.scheda)
        vista.rowHeight = Self.altezzaRiga
        vista.intercellSpacing = .zero
        vista.style = .plain
        vista.allowsMultipleSelection = true
        vista.allowsColumnReordering = false
        vista.columnAutoresizingStyle = .noColumnAutoresizing
        vista.headerView = TestataTabella(frame: NSRect(x: 0, y: 0, width: 100, height: Self.altezzaTestata))
        vista.setAccessibilityLabel("Risultato della query")

        let scorrimento = ScorrimentoTabella()
        scorrimento.hasVerticalScroller = true
        scorrimento.hasHorizontalScroller = true
        scorrimento.autohidesScrollers = true
        scorrimento.borderType = .noBorder
        scorrimento.drawsBackground = true
        scorrimento.backgroundColor = NSColor(Colori.scheda)
        scorrimento.documentView = vista
        scorrimento.quandoCambia = { [weak vista, weak scorrimento] in
            guard let vista, let scorrimento else { return }
            vista.coordinatore?.distribuisci(scorrimento.contentSize.width, in: vista)
        }
        return scorrimento
    }

    func updateNSView(_ scorrimento: NSScrollView, context: Context) {
        guard let vista = scorrimento.documentView as? VistaTabella else { return }
        context.coordinator.mostra(tabella, in: vista)
    }

    @MainActor
    final class Coordinatore: NSObject, NSTableViewDataSource, NSTableViewDelegate {
        private(set) var tabella: Tabella?
        private var numeriche: [Bool] = []
        /// Quanto servirebbe a ogni colonna per mostrare i suoi valori per intero, e quanto ha ricevuto.
        private var intere: [CGFloat] = [], assegnate: [CGFloat] = []

        func mostra(_ nuova: Tabella, in vista: NSTableView) {
            guard nuova != tabella else { return }
            tabella = nuova
            numeriche = nuova.colonne.indices.map { colonna in
                let valori = nuova.righe.prefix(500).map { $0[colonna] }.filter { !$0.eNullo }
                return !valori.isEmpty && valori.allSatisfy(\.eNumero)
            }
            vista.tableColumns.forEach(vista.removeTableColumn)
            intere = nuova.colonne.enumerated().map { indice, nome in larghezza(nome, nuova.righe.prefix(200).map { $0[indice] }) }
            assegnate = intere.map { min($0, Self.massima) }
            for (indice, nome) in nuova.colonne.enumerated() {
                let colonna = NSTableColumn(identifier: .init(String(indice)))
                colonna.title = nome
                colonna.headerCell = CellaTestata(textCell: nome)
                colonna.headerCell.alignment = numeriche[indice] ? .right : .left
                colonna.width = assegnate[indice]
                colonna.minWidth = 40
                colonna.maxWidth = 1_200
                vista.addTableColumn(colonna)
            }
            distribuisci(vista.enclosingScrollView?.contentSize.width ?? 0, in: vista)
            vista.reloadData()
        }

        /// Un testo lungo si ferma a una larghezza massima, ma prende lo spazio che a destra resterebbe vuoto.
        func distribuisci(_ larghezza: CGFloat, in vista: NSTableView) {
            guard intere.count == vista.tableColumns.count else { return }
            var libero = max(0, floor(larghezza) - intere.reduce(0) { $0 + min($1, Self.massima) })
            for (indice, colonna) in vista.tableColumns.enumerated() where intere[indice] > Self.massima {
                let nuova = min(intere[indice], Self.massima + libero, colonna.maxWidth)
                libero -= nuova - Self.massima
                // Una colonna allargata o ristretta a mano resta com'è.
                guard colonna.width == assegnate[indice], nuova != assegnate[indice] else { continue }
                assegnate[indice] = nuova
                colonna.width = nuova
            }
        }

        private static let massima: CGFloat = 380

        private func larghezza(_ nome: String, _ valori: [ValoreSQL]) -> CGFloat {
            let testata = (nome as NSString).size(withAttributes: [.font: CellaTestata.carattere]).width
            let celle = valori.map {
                (AspettoValore.testo($0) as NSString).size(withAttributes: [.font: Self.carattere]).width
            }.max() ?? 0
            return ceil(max(testata, celle)) + 26
        }

        static let carattere = NSFont.monospacedDigitSystemFont(ofSize: 13, weight: .regular)
        private static let corsivo = NSFontManager.shared.convert(.systemFont(ofSize: 13), toHaveTrait: .italicFontMask)

        func numberOfRows(in tableView: NSTableView) -> Int { tabella?.righe.count ?? 0 }

        func tableView(_ tableView: NSTableView, viewFor colonna: NSTableColumn?, row: Int) -> NSView? {
            guard let tabella, let colonna, let indice = Int(colonna.identifier.rawValue),
                  row < tabella.righe.count, indice < tabella.righe[row].count else { return nil }
            let riuso = NSUserInterfaceItemIdentifier("cella")
            let cella = tableView.makeView(withIdentifier: riuso, owner: nil) as? CellaRisultato ?? {
                let nuova = CellaRisultato()
                nuova.identifier = riuso
                return nuova
            }()
            let valore = tabella.righe[row][indice]
            let particolare = AspettoValore.particolare(valore)
            let campo = cella.campo
            campo.stringValue = AspettoValore.testo(valore).replacingOccurrences(of: "\n", with: " ⏎ ")
            campo.font = particolare ? Self.corsivo : Self.carattere
            campo.textColor = NSColor(particolare ? Colori.arancio : Colori.testo)
            campo.alignment = numeriche[indice] ? .right : .left
            campo.toolTip = campo.stringValue.count > 40 ? AspettoValore.testo(valore) : nil
            return cella
        }

        func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? { RigaRisultato() }

        /// Le righe come testo separato da tabulazioni, pronto per un foglio di calcolo.
        func testo(righe: IndexSet?, intestazioni: Bool) -> String {
            guard let tabella else { return "" }
            let scelte = righe.map { indici in indici.compactMap { $0 < tabella.righe.count ? tabella.righe[$0] : nil } }
                ?? tabella.righe
            let corpo = scelte.map { $0.map(\.descrizione).joined(separator: "\t") }
            return ((intestazioni ? [tabella.colonne.joined(separator: "\t")] : []) + corpo).joined(separator: "\n")
        }
    }
}

private final class CellaRisultato: NSTableCellView {
    let campo = NSTextField(labelWithString: "")

    init() {
        super.init(frame: .zero)
        campo.lineBreakMode = .byTruncatingTail
        campo.translatesAutoresizingMaskIntoConstraints = false
        addSubview(campo)
        textField = campo
        NSLayoutConstraint.activate([
            campo.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 11),
            campo.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -11),
            campo.centerYAnchor.constraint(equalTo: centerYAnchor),
        ])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { nil }
}

private final class RigaRisultato: NSTableRowView {
    /// La linea fra una riga e l'altra. Quella di `gridStyleMask` su macOS 15 non si vede, se fra le celle non c'è spazio.
    override func drawBackground(in dirtyRect: NSRect) {
        super.drawBackground(in: dirtyRect)
        NSColor(Colori.bordo).setFill()
        NSRect(x: 0, y: isFlipped ? bounds.maxY - 1 : 0, width: bounds.width, height: 1).fill()
    }

    override func drawSelection(in dirtyRect: NSRect) {
        NSColor(Colori.accento).withAlphaComponent(0.18).setFill()
        bounds.fill()
    }

    /// Il testo resta scuro anche sulla riga selezionata.
    override var interiorBackgroundStyle: NSView.BackgroundStyle { .normal }
}

private final class CellaTestata: NSTableHeaderCell {
    static let carattere = NSFont.systemFont(ofSize: 13, weight: .semibold)

    override func draw(withFrame riquadro: NSRect, in vista: NSView) {
        NSColor(Colori.testataTabella).setFill()
        riquadro.fill()
        NSColor(Colori.bordo).setFill()
        NSRect(x: riquadro.minX, y: riquadro.maxY - 1, width: riquadro.width, height: 1).fill()
        let stile = NSMutableParagraphStyle()
        stile.alignment = alignment
        stile.lineBreakMode = .byTruncatingTail
        let testo = NSAttributedString(string: stringValue, attributes: [
            .font: Self.carattere, .foregroundColor: NSColor(Colori.testo), .paragraphStyle: stile,
        ])
        let alto = testo.size().height
        testo.draw(in: NSRect(x: riquadro.minX + 11, y: riquadro.midY - alto / 2,
                              width: riquadro.width - 22, height: alto))
    }
}

private final class TestataTabella: NSTableHeaderView {
    override func draw(_ dirtyRect: NSRect) {
        NSColor(Colori.testataTabella).setFill()
        bounds.fill()
        NSColor(Colori.bordo).setFill()
        NSRect(x: 0, y: bounds.maxY - 1, width: bounds.width, height: 1).fill()
        super.draw(dirtyRect)
    }
}

private final class ScorrimentoTabella: NSScrollView {
    /// Chiamata quando le parti si ridispongono, per esempio perché la finestra è più larga.
    var quandoCambia: () -> Void = {}

    override func tile() {
        super.tile()
        quandoCambia()
    }

    override func scrollWheel(with event: NSEvent) {
        let contenuto = documentView?.frame.height ?? 0
        let verticale = abs(event.scrollingDeltaY) > abs(event.scrollingDeltaX)
        if verticale, contenuto <= contentView.bounds.height + 1 {
            nextResponder?.scrollWheel(with: event)
        } else {
            super.scrollWheel(with: event)
        }
    }
}

private final class VistaTabella: NSTableView {
    weak var coordinatore: TabellaAppKit.Coordinatore?

    @objc func copy(_ sender: Any?) {
        copia(selectedRowIndexes.isEmpty ? nil : selectedRowIndexes, intestazioni: selectedRowIndexes.isEmpty)
    }

    @objc private func copiaTutto(_ sender: Any?) { copia(nil, intestazioni: true) }

    private func copia(_ righe: IndexSet?, intestazioni: Bool) {
        guard let testo = coordinatore?.testo(righe: righe, intestazioni: intestazioni) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(testo, forType: .string)
    }

    override func menu(for event: NSEvent) -> NSMenu? {
        let menu = NSMenu()
        if !selectedRowIndexes.isEmpty {
            menu.addItem(withTitle: "Copia le righe selezionate", action: #selector(copy(_:)), keyEquivalent: "")
        }
        menu.addItem(withTitle: "Copia tutta la tabella", action: #selector(copiaTutto(_:)), keyEquivalent: "")
        return menu
    }
}
