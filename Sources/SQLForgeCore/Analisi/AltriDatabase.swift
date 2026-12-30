/// Ciò che si scrive in altri database, o che verrebbe da scrivere in italiano, e come si ottiene in SQLite.
enum AltriDatabase {
    /// Il rimedio per una funzione che SQLite non conosce.
    /// - Parameter argomento: il valore fra le parentesi, da ripetere nell'esempio.
    static func funzione(_ nome: String, argomento: String?) -> String? {
        let data = argomento ?? "data", testo = argomento ?? "nome"
        func siScrive(_ altra: String) -> String { "In SQLite si scrive \(altra)." }
        switch nome.uppercased() {
        case "YEAR", "ANNO": return "L’anno di una data si ricava con strftime('%Y', \(data))."
        case "MONTH", "MESE": return "Il mese di una data si ricava con strftime('%m', \(data))."
        case "DAY", "DAYOFMONTH", "GIORNO": return "Il giorno del mese si ricava con strftime('%d', \(data))."
        case "DATE_FORMAT", "TO_CHAR", "DATEPART", "DATE_PART":
            return "Una parte di una data si ricava con strftime, per esempio strftime('%Y-%m', data)."
        case "NOW", "GETDATE", "SYSDATE", "CURDATE", "TODAY", "OGGI":
            return "La data di oggi si ottiene con date('now'). Negli esercizi usa la data scritta nella consegna."
        case "DATEDIFF", "TIMESTAMPDIFF": return "I giorni fra due date sono la differenza fra i loro julianday(…)."
        case "DATEADD", "DATE_ADD", "ADDDATE", "DATE_SUB":
            return "Per spostare una data usa date, per esempio date(data, '+7 days')."
        case "TO_DATE", "STR_TO_DATE": return "Una data è già un testo, come '2026-03-10': non serve convertirla."
        case "LEN", "CHAR_LENGTH", "LUNGHEZZA": return siScrive("LENGTH(\(testo))")
        case "UCASE", "MAIUSCOLO": return siScrive("UPPER(\(testo))")
        case "LCASE", "MINUSCOLO": return siScrive("LOWER(\(testo))")
        case "LEFT": return "I primi caratteri di un testo si leggono con SUBSTR, per esempio SUBSTR(\(testo), 1, 3)."
        case "RIGHT": return "Gli ultimi caratteri di un testo si leggono con SUBSTR, per esempio SUBSTR(\(testo), -3)."
        case "MID": return "Una parte di un testo si legge con SUBSTR, per esempio SUBSTR(\(testo), 2, 3)."
        case "CHARINDEX", "LOCATE", "POSITION", "STRPOS":
            return "La posizione di un testo dentro un altro si ottiene con INSTR, per esempio INSTR(nome, 'a')."
        case "CONCAT", "CONCAT_WS", "CONCATENA": return "Due testi si uniscono con ||, per esempio nome || ' ' || citta."
        case "ISNULL", "NVL": return "Un valore al posto di un dato mancante si ottiene con COALESCE, per esempio COALESCE(\(testo), 'assente')."
        case "IF", "IIF", "SWITCH", "DECODE": return "La scelta fra più valori si scrive CASE WHEN … THEN … ELSE … END."
        case "AVERAGE", "MEAN", "MEDIA": return siScrive("AVG(\(argomento ?? "…"))")
        case "SOMMA": return siScrive("SUM(\(argomento ?? "…"))")
        case "CONTA", "CONTEGGIO": return siScrive("COUNT(\(argomento ?? "*"))")
        case "MASSIMO": return siScrive("MAX(\(argomento ?? "…"))")
        case "MINIMO": return siScrive("MIN(\(argomento ?? "…"))")
        case "ARROTONDA": return siScrive("ROUND(\(argomento ?? "…"))")
        case "STRING_AGG", "LISTAGG": return siScrive("GROUP_CONCAT")
        case "TOP": return limite
        default: return nil
        }
    }

    /// Il numero di un mese scritto a parole, in italiano o in inglese.
    static func mese(_ parola: String) -> Int? {
        let italiano = ["GENNAIO", "FEBBRAIO", "MARZO", "APRILE", "MAGGIO", "GIUGNO", "LUGLIO", "AGOSTO", "SETTEMBRE", "OTTOBRE", "NOVEMBRE", "DICEMBRE"]
        let inglese = ["JANUARY", "FEBRUARY", "MARCH", "APRIL", "MAY", "JUNE", "JULY", "AUGUST", "SEPTEMBER", "OCTOBER", "NOVEMBER", "DECEMBER"]
        return (italiano.firstIndex(of: parola.uppercased()) ?? inglese.firstIndex(of: parola.uppercased())).map { $0 + 1 }
    }

    /// Le parole che altrove fanno numerare le righe da sole.
    static let numerazione: Set<String> = ["AUTO_INCREMENT", "IDENTITY", "SERIAL"]

    static let limite = "Per limitare le righe scrivi LIMIT in fondo alla query."

    /// Il rimedio per una parola che SQLite non accetta all'inizio di un comando.
    static func comando(_ parola: String) -> String? {
        switch parola.uppercased() {
        case "SHOW", "DESCRIBE", "DESC": return "Le tabelle e le loro colonne sono nella scheda dei dati."
        case "USE": return "L’archivio è già aperto: scrivi subito la query."
        case "TRUNCATE": return "Per eliminare tutte le righe scrivi DELETE FROM e il nome della tabella."
        case "START": return "Una transazione comincia con BEGIN."
        default: return nil
        }
    }

    /// Quanti valori vuole una funzione, quando il loro numero è sbagliato.
    static func argomenti(_ nome: String, conAsterisco: Bool) -> String? {
        switch nome.uppercased() {
        case "COUNT": return "COUNT vuole una colonna sola, oppure l’asterisco per contare tutte le righe."
        case "SUM", "AVG", "MIN", "MAX", "TOTAL", "UPPER", "LOWER", "LENGTH", "ABS":
            return "\(nome) vuole un valore solo" + (conAsterisco ? ": l’asterisco si usa soltanto con COUNT." : ".")
        case "ROW_NUMBER", "RANK", "DENSE_RANK": return "\(nome) si scrive con le parentesi vuote: \(nome)()."
        case "COALESCE", "IFNULL": return "\(nome) vuole la colonna e il valore da mostrare quando il dato manca, separati da una virgola."
        case "NULLIF": return "NULLIF vuole due valori separati da una virgola."
        case "ROUND": return "ROUND vuole il numero e, dopo la virgola, quanti decimali tenere."
        case "SUBSTR", "SUBSTRING": return "SUBSTR vuole il testo, la posizione da cui partire e quanti caratteri leggere."
        case "REPLACE": return "REPLACE vuole il testo, la parte da cercare e quella da mettere al suo posto."
        default: return nil
        }
    }
}
