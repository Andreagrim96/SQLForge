PRAGMA foreign_keys = ON;
BEGIN;
CREATE TABLE clienti(id INTEGER PRIMARY KEY, nome TEXT NOT NULL, citta TEXT NOT NULL, email TEXT UNIQUE);
CREATE TABLE prodotti(id INTEGER PRIMARY KEY, nome TEXT NOT NULL, categoria TEXT NOT NULL, prezzo INTEGER NOT NULL CHECK(prezzo>=0), scorte INTEGER NOT NULL CHECK(scorte>=0));
CREATE TABLE ordini(id INTEGER PRIMARY KEY, cliente_id INTEGER NOT NULL REFERENCES clienti(id), data TEXT NOT NULL, stato TEXT NOT NULL CHECK(stato IN ('pagato','aperto','annullato')));
CREATE TABLE righe(ordine_id INTEGER NOT NULL REFERENCES ordini(id), prodotto_id INTEGER NOT NULL REFERENCES prodotti(id), qta INTEGER NOT NULL CHECK(qta>0), unitario INTEGER NOT NULL CHECK(unitario>=0), PRIMARY KEY(ordine_id,prodotto_id));
INSERT INTO clienti VALUES
(1,'Ada','Roma','ada@example.org'),(2,'Bruno','Milano',NULL),(3,'Carla','Roma','carla@example.org'),
(4,'Diego','Torino',NULL),(5,'Elisa','Genova','elisa@example.org'),(6,'Ada','Bari',NULL),(7,'Fabio','Roma','fabio@example.org'),(8,'Gaia','Bari',NULL);
INSERT INTO prodotti VALUES
(1,'Penna','Scrittura',150,40),(2,'Matita','Scrittura',100,0),(3,'Quaderno','Carta',350,12),
(4,'Agenda','Carta',1200,5),(5,'Zaino','Accessori',3500,2),(6,'Astuccio','Accessori',900,0),
(7,'Blocco','Carta',350,20),(8,'Righello','Disegno',200,9),(9,'Pennello','Disegno',500,5),(10,'Cartella','Accessori',1200,6);
INSERT INTO ordini VALUES
(1,1,'2025-12-31','pagato'),(2,2,'2026-01-01','pagato'),(3,1,'2026-01-15','aperto'),
(4,3,'2026-01-31','pagato'),(5,5,'2026-02-01','annullato'),(6,2,'2026-02-05','pagato'),
(7,6,'2026-02-05','pagato'),(8,3,'2026-02-28','aperto'),(9,1,'2026-03-01','pagato'),
(10,4,'2026-03-02','annullato'),(11,2,'2026-03-08','aperto'),(12,1,'2026-03-10','pagato');
INSERT INTO righe VALUES
(1,1,3,120),(1,3,2,300),(2,5,1,3300),(2,2,4,100),(3,3,1,350),(4,1,2,150),(4,4,1,1000),
(5,5,2,3500),(6,3,3,350),(6,7,2,350),(7,8,1,200),(7,2,5,90),(8,6,1,900),
(9,5,1,3500),(9,1,1,150),(10,9,2,500),(11,3,2,350),(12,4,1,1200),(12,7,2,350);
COMMIT;
