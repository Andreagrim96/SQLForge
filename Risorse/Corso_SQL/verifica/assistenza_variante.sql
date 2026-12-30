INSERT INTO tecnici VALUES(8,'Anna','Roma');
INSERT INTO ticket VALUES(18,'Errore rete','Rete',1,'2026-03-03',NULL,8),(19,'Mouse','Hardware',3,'2026-02-01','2026-02-02',2);
INSERT INTO interventi VALUES(18,18,40),(19,18,5),(20,19,10); UPDATE ticket SET tecnico_id=1 WHERE id=9;
