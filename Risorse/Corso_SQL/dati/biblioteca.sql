PRAGMA foreign_keys = ON;
BEGIN;
CREATE TABLE lettori(id INTEGER PRIMARY KEY, nome TEXT NOT NULL, citta TEXT NOT NULL);
CREATE TABLE libri(id INTEGER PRIMARY KEY, titolo TEXT NOT NULL, genere TEXT NOT NULL, anno INTEGER NOT NULL);
CREATE TABLE prestiti(id INTEGER PRIMARY KEY, lettore_id INTEGER NOT NULL REFERENCES lettori(id), libro_id INTEGER NOT NULL REFERENCES libri(id), inizio TEXT NOT NULL, scadenza TEXT NOT NULL, reso TEXT, CHECK(scadenza>=inizio), CHECK(reso IS NULL OR reso>=inizio));
INSERT INTO lettori VALUES(1,'Iris','Roma'),(2,'Leo','Napoli'),(3,'Mia','Pisa'),(4,'Nico','Roma'),(5,'Olga','Bari'),(6,'Sara','Napoli');
INSERT INTO libri VALUES(1,'Vento del nord','Romanzo',2018),(2,'Il ponte','Giallo',2020),(3,'Mappe','Saggio',2022),(4,'Orbite','Saggio',2024),(5,'Una stanza','Giallo',2020),(6,'Voci','Romanzo',2010),(7,'Alba','Poesia',2023),(8,'La baia','Romanzo',2025);
INSERT INTO prestiti VALUES
(1,1,2,'2026-01-02','2026-01-16','2026-01-14'),(2,3,1,'2026-01-08','2026-01-22','2026-01-25'),
(3,1,5,'2026-02-01','2026-02-15',NULL),(4,2,3,'2026-02-10','2026-02-24','2026-02-24'),
(5,4,2,'2026-02-15','2026-03-01',NULL),(6,2,4,'2026-02-24','2026-03-10',NULL),
(7,1,1,'2026-03-01','2026-03-15',NULL),(8,5,7,'2026-03-02','2026-03-16',NULL),
(9,3,3,'2026-03-03','2026-03-17','2026-03-08');
COMMIT;
