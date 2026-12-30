INSERT INTO clienti VALUES(19,'Ada','Roma',NULL),(20,'Rino','Pisa','r@example.org');
INSERT INTO prodotti VALUES(14,'Penna blu','Scrittura',350,0),(22,'Portapenne','Accessori',4200,3);
INSERT INTO ordini VALUES(20,19,'2026-01-31','pagato'),(21,1,'2026-03-10','pagato');
INSERT INTO righe VALUES(20,14,2,300),(21,4,1,1200);
UPDATE prodotti SET scorte=8 WHERE id=2;INSERT INTO ordini VALUES(22,7,'2026-03-01','aperto'),(23,8,'2026-03-10','annullato'); INSERT INTO righe VALUES(22,4,1,1000),(23,1,1,150);
