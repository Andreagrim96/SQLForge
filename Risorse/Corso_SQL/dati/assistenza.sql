PRAGMA foreign_keys = ON;
BEGIN;
CREATE TABLE tecnici(id INTEGER PRIMARY KEY, nome TEXT NOT NULL, sede TEXT NOT NULL);
CREATE TABLE ticket(id INTEGER PRIMARY KEY, oggetto TEXT NOT NULL, area TEXT NOT NULL, priorita INTEGER NOT NULL CHECK(priorita BETWEEN 1 AND 3), apertura TEXT NOT NULL, chiusura TEXT, tecnico_id INTEGER REFERENCES tecnici(id), CHECK(chiusura IS NULL OR chiusura>=apertura));
CREATE TABLE interventi(id INTEGER PRIMARY KEY, ticket_id INTEGER NOT NULL REFERENCES ticket(id), minuti INTEGER NOT NULL CHECK(minuti>0));
INSERT INTO tecnici VALUES(1,'Anna','Roma'),(2,'Luca','Bari'),(3,'Eva','Roma'),(4,'Marco','Pisa'),(5,'Sara','Bari');
INSERT INTO ticket VALUES
(1,'Rete lenta','Rete',2,'2026-01-28','2026-01-30',1),(2,'Schermo nero','Hardware',1,'2026-02-01',NULL,2),
(3,'Cambio mouse','Hardware',3,'2026-02-02','2026-02-02',3),(4,'Errore stampa','Software',2,'2026-02-11',NULL,NULL),
(5,'WiFi assente','Rete',1,'2026-02-12','2026-02-16',1),(6,'Aggiornamento','Software',3,'2026-02-25',NULL,4),
(7,'Cavo rotto','Rete',2,'2026-02-28','2026-03-02',2),(8,'Disco pieno','Hardware',1,'2026-03-01',NULL,1),
(9,'Errore avvio','Software',1,'2026-03-01',NULL,NULL),(10,'Nuova presa','Rete',3,'2026-03-04',NULL,3),
(11,'Tastiera','Hardware',2,'2026-03-05','2026-03-06',2),(12,'Errore video','Software',2,'2026-03-07',NULL,1);
INSERT INTO interventi VALUES(1,1,15),(2,1,25),(3,2,45),(4,3,10),(5,5,60),(6,5,30),(7,6,15),(8,7,20),(9,8,45),(10,8,45),(11,11,15),(12,12,30);
COMMIT;
