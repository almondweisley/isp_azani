-- latest_dml_azani.sql
-- Sample data for the Azani ISP database. Run azani_db_ddl.sql first.
-- Clears every table first, so you can run it more than once.
-- Every figure comes from the SCO200 brief. The data is a snapshot taken on 2026-12-10.
--
-- How it was made: the 32 original institutions (to 30 Nov) were loaded, then 20 more
-- institutions and every later event were entered through the app's own Java services, in
-- date order, with billing run on the 1st and the 11th of each month. Every fine,
-- disconnection, discount and amount below is therefore exactly what the app produces.
--
-- Timeline
--   August 2026     registrations, site visits, equipment, installations;
--                   ids 33 to 37 start service in August, the original 32 on 1 Sept
--   Aug to Nov      billing months. A bill falls due at the end of its month; unpaid then
--                   = 15 percent fine (once); bill + fine unpaid by the 10th of the next
--                   month = disconnection on the 11th; reconnection needs the bill, the
--                   fine and the KSh 1,000 fee.
--   1 Dec 2026      November bills still unpaid are fined.
--   10 Dec 2026     snapshot. December bills fall due on 31 Dec, so none is overdue yet.
--                   November bills still unpaid lead to disconnection when billing runs
--                   on or after 11 Dec.
--
-- Rules the rows follow (they match the Java services)
--   * A late month is ONE monthly payment of bill + fine; its fine row is settled.
--   * A month is billed if the service was live on its 1st; no charge while disconnected.
--   * Upgrade discount (10 percent of the new plan) applies in the upgrade month only.
--   * A reconnection payment carries the billing month that caused the disconnection.
--   * A disconnected institution has status 'suspended' and its subscription status
--     'disconnected'; reconnection sets both back to 'active'.
--   * Paying the installation fee also records the installation.
--
-- Scenarios (everyone else pays on time every month)
--   4  Egerton           Sept unpaid -> fined, disconnected 11 Oct, paid + reconnected 14 Oct
--   6  Moi               Oct and Nov unpaid -> fined, disconnected 11 Nov (defaulter)
--   8  Pwani             Oct unpaid -> fined, disconnected 11 Nov, paid + reconnected 13 Nov
--   9  TU-K, 27 Thika TTI  Nov unpaid -> fined 1 Dec (defaulters)
--   16 Maseno School     Sept paid late on 5 Oct -> fined, not disconnected
--   18 Nakuru High       Sept and Oct unpaid -> two fines, disconnected 11 Oct (defaulter)
--   21 Kenya Utalii      Oct unpaid -> disconnected 11 Nov; Oct paid 20 Nov; Nov paid late
--                        3 Dec; reconnected 3 Dec
--   24 Kisumu Poly       Oct paid late on 6 Nov -> fined, not disconnected
--   29 Kibera Hill       Sept unpaid -> disconnected 11 Oct, paid + reconnected 20 Oct
--   30 Lakeview          Sept paid late on 3 Oct; upgraded 4 -> 10 Mbps on 2 Dec
--   31 Mwatate           Oct paid late on 4 Nov; upgraded 4 -> 10 Mbps on 5 Nov
--   11 Alliance, 19 KMTC upgraded on 1 Oct (10 -> 25 and 20 -> 50 Mbps)
--   12 Kenya High        upgraded 10 -> 20 Mbps on 1 Dec
--   33 Olympic           Aug and Sept unpaid -> disconnected 11 Sept (defaulter)
--   34 Moi Avenue        Aug unpaid -> disconnected 11 Sept, paid + reconnected 15 Sept
--   35 Kilimani          upgraded 10 -> 20 Mbps on 20 Aug; Nov unpaid (defaulter)
--   36 Precious Blood    upgraded 10 -> 25 Mbps on 2 Sept; Nov unpaid (defaulter)
--   37 Nyeri Junior      upgraded 4 -> 10 Mbps on 3 Sept; Oct paid late on 5 Nov
--   38 Thika Road Jr     bought 8 PCs + LAN; Sept unpaid -> disconnected 11 Oct,
--                        paid + reconnected 16 Oct
--   39 Machakos School   bought a 60-node LAN; Oct and Nov unpaid -> disconnected 11 Nov
--                        (defaulter)
--   40 Kakamega          upgraded 10 -> 20 Mbps on 2 Oct; Nov unpaid (defaulter)
--   41 Meru Poly         bought 25 PCs; upgraded 25 -> 50 Mbps on 3 Nov
--   42 Kisii Poly        Oct unpaid -> disconnected 11 Nov, paid + reconnected 20 Nov
--   43 Bungoma Primary   bought 6 PCs + LAN; upgraded 4 -> 10 Mbps on 2 Nov
--   44 Garissa, 45 Embu  Nov unpaid (defaulters); Embu bought a 25-node LAN
--   46 Nyeri Poly        bought 12 PCs
--   47 Malindi           service from 1 Dec; upgraded 4 -> 10 Mbps on 3 Dec
--   11, 19, 25, 29, 38, 39, 41, 43, 45, 46  failed the first visit, bought equipment,
--                        passed a follow-up visit
--
-- Left part-way, so each form has something to do when you test the app
--   28 KIMC, 32 Ridgeway   registered; first visit found them not ready; nothing bought
--   48 Kitale, 50 Isiolo   ready and installed, not yet subscribed     (Subscriptions)
--   49 Voi                 not ready; bought 10 PCs + LAN; no follow-up visit yet (Site visits)
--   51 Naivasha            registration fee paid, no site visit yet    (Site visits)
--   52 Kajiado             registered, registration fee not paid yet   (Payments)
--   Most December bills    not yet paid                                (Payments)
--   Nov defaulters         can pay the bill + fine                     (Billing)
--   6, 18, 33, 39          disconnected: clear every bill and fine, then Reconnect (Billing)
--
-- Explicit ids keep every foreign key pointing at the right row; after a TRUNCATE the
-- AUTO_INCREMENT counters continue from the highest id loaded.

USE azani_db;

-- 1. Clear every table
SET FOREIGN_KEY_CHECKS = 0;
TRUNCATE TABLE disconnections;
TRUNCATE TABLE overdue_fines;
TRUNCATE TABLE payments;
TRUNCATE TABLE upgrades;
TRUNCATE TABLE subscriptions;
TRUNCATE TABLE bandwidth_plans;
TRUNCATE TABLE installations;
TRUNCATE TABLE equipment_orders;
TRUNCATE TABLE lan_node_tiers;
TRUNCATE TABLE readiness_assessments;
TRUNCATE TABLE contact_persons;
TRUNCATE TABLE institutions;
SET FOREIGN_KEY_CHECKS = 1;

-- 2. Price lists (brief Tables 1 and 2)
INSERT INTO bandwidth_plans (plan_id, mbps, monthly_cost) VALUES
    (1, 4, 1200.00),
    (2, 10, 2000.00),
    (3, 20, 3500.00),
    (4, 25, 4000.00),
    (5, 50, 7000.00);

INSERT INTO lan_node_tiers (tier_id, min_nodes, max_nodes, cost) VALUES
    (1, 2, 10, 10000.00),
    (2, 11, 20, 20000.00),
    (3, 21, 40, 30000.00),
    (4, 41, 100, 40000.00);

-- 3. Institutions
INSERT INTO institutions (institution_id, name, type, address, registered_on, status) VALUES
    (1, 'University of Nairobi', 'college', 'University Way, Nairobi', '2026-08-03', 'active'),  -- id 1
    (2, 'Kenyatta University', 'college', 'Kahawa, Nairobi', '2026-08-03', 'active'),  -- id 2
    (3, 'Jomo Kenyatta University of Agriculture and Technology', 'college', 'Juja, Kiambu County', '2026-08-03', 'active'),  -- id 3
    (4, 'Egerton University', 'college', 'Njoro, Nakuru County', '2026-08-04', 'active'),  -- id 4
    (5, 'Maseno University', 'college', 'Maseno, Kisumu County', '2026-08-04', 'active'),  -- id 5
    (6, 'Moi University', 'college', 'Kesses, Uasin Gishu County', '2026-08-04', 'suspended'),  -- id 6
    (7, 'University of Eldoret', 'college', 'Kapseret, Uasin Gishu County', '2026-08-05', 'active'),  -- id 7
    (8, 'Pwani University', 'college', 'Kilifi, Kilifi County', '2026-08-05', 'active'),  -- id 8
    (9, 'Technical University of Kenya', 'college', 'Haile Selassie Avenue, Nairobi', '2026-08-05', 'active'),  -- id 9
    (10, 'Strathmore University', 'college', 'Madaraka Estate, Nairobi', '2026-08-06', 'active'),  -- id 10
    (11, 'Alliance High School', 'senior', 'Kikuyu, Kiambu County', '2026-08-06', 'active'),  -- id 11
    (12, 'The Kenya High School', 'senior', 'Kileleshwa, Nairobi', '2026-08-06', 'active'),  -- id 12
    (13, 'Mangu High School', 'senior', 'Thika, Kiambu County', '2026-08-07', 'active'),  -- id 13
    (14, 'Starehe Boys Centre and School', 'senior', 'Nairobi', '2026-08-07', 'active'),  -- id 14
    (15, 'Loreto High School Limuru', 'senior', 'Limuru, Kiambu County', '2026-08-07', 'active'),  -- id 15
    (16, 'Maseno School', 'senior', 'Maseno, Kisumu County', '2026-08-08', 'active'),  -- id 16
    (17, 'Kapsabet Boys High School', 'senior', 'Kapsabet, Nandi County', '2026-08-08', 'active'),  -- id 17
    (18, 'Nakuru High School', 'senior', 'Nakuru, Nakuru County', '2026-08-08', 'suspended'),  -- id 18
    (19, 'Kenya Medical Training College', 'college', 'Old Mbagathi Road, Nairobi', '2026-08-09', 'active'),  -- id 19
    (20, 'Kenya Institute of Highways and Building Technology', 'college', 'Ngong Road, Nairobi', '2026-08-09', 'active'),  -- id 20
    (21, 'Kenya Utalii College', 'college', 'Thika Road, Nairobi', '2026-08-09', 'active'),  -- id 21
    (22, 'Nairobi Technical Training Institute', 'college', 'Ngara, Nairobi', '2026-08-10', 'active'),  -- id 22
    (23, 'Rift Valley Institute of Science and Technology', 'college', 'Nakuru, Nakuru County', '2026-08-10', 'active'),  -- id 23
    (24, 'Kisumu National Polytechnic', 'college', 'Kisumu, Kisumu County', '2026-08-10', 'active'),  -- id 24
    (25, 'Mombasa Technical Training Institute', 'college', 'Mombasa, Mombasa County', '2026-08-11', 'active'),  -- id 25
    (26, 'Eldoret National Polytechnic', 'college', 'Eldoret, Uasin Gishu County', '2026-08-11', 'active'),  -- id 26
    (27, 'Thika Technical Training Institute', 'college', 'Thika, Kiambu County', '2026-08-11', 'active'),  -- id 27
    (28, 'Kenya Institute of Mass Communication', 'college', 'South C, Nairobi', '2026-08-12', 'inactive'),  -- id 28
    (29, 'Kibera Hill Primary School', 'primary', 'Kibera, Nairobi', '2026-08-12', 'active'),  -- id 29
    (30, 'Lakeview Primary School', 'primary', 'Kisumu, Kisumu County', '2026-08-12', 'active'),  -- id 30
    (31, 'Mwatate Junior School', 'junior', 'Mwatate, Taita Taveta County', '2026-08-13', 'active'),  -- id 31
    (32, 'Ridgeway Junior School', 'junior', 'Ruiru, Kiambu County', '2026-08-13', 'inactive'),  -- id 32
    (33, 'Olympic Primary School', 'primary', 'Kibera, Nairobi', '2026-08-01', 'suspended'),  -- id 33
    (34, 'Moi Avenue Primary School', 'primary', 'Moi Avenue, Nairobi', '2026-08-01', 'active'),  -- id 34
    (35, 'Kilimani Junior School', 'junior', 'Kilimani, Nairobi', '2026-08-02', 'active'),  -- id 35
    (36, 'Precious Blood Riruta', 'senior', 'Riruta, Nairobi', '2026-08-02', 'active'),  -- id 36
    (37, 'Nyeri Junior School', 'junior', 'Nyeri, Nyeri County', '2026-08-03', 'active'),  -- id 37
    (38, 'Thika Road Junior School', 'junior', 'Kasarani, Nairobi', '2026-08-18', 'active'),  -- id 38
    (39, 'Machakos School', 'senior', 'Machakos, Machakos County', '2026-08-19', 'suspended'),  -- id 39
    (40, 'Kakamega School', 'senior', 'Kakamega, Kakamega County', '2026-08-20', 'active'),  -- id 40
    (41, 'Meru National Polytechnic', 'college', 'Meru, Meru County', '2026-08-21', 'active'),  -- id 41
    (42, 'Kisii National Polytechnic', 'college', 'Kisii, Kisii County', '2026-09-02', 'active'),  -- id 42
    (43, 'Bungoma Primary School', 'primary', 'Bungoma, Bungoma County', '2026-09-09', 'active'),  -- id 43
    (44, 'Garissa Junior School', 'junior', 'Garissa, Garissa County', '2026-09-16', 'active'),  -- id 44
    (45, 'Embu Junior School', 'junior', 'Embu, Embu County', '2026-10-07', 'active'),  -- id 45
    (46, 'Nyeri National Polytechnic', 'college', 'Nyeri, Nyeri County', '2026-10-13', 'active'),  -- id 46
    (47, 'Malindi Junior School', 'junior', 'Malindi, Kilifi County', '2026-11-10', 'active'),  -- id 47
    (48, 'Kitale Primary School', 'primary', 'Kitale, Trans Nzoia County', '2026-11-20', 'active'),  -- id 48
    (49, 'Voi Primary School', 'primary', 'Voi, Taita Taveta County', '2026-12-02', 'active'),  -- id 49
    (50, 'Isiolo Girls High School', 'senior', 'Isiolo, Isiolo County', '2026-12-05', 'active'),  -- id 50
    (51, 'Naivasha Junior School', 'junior', 'Naivasha, Nakuru County', '2026-12-08', 'active'),  -- id 51
    (52, 'Kajiado Primary School', 'primary', 'Kajiado, Kajiado County', '2026-12-09', 'active');  -- id 52

-- 4. Contact persons
INSERT INTO contact_persons (contact_id, institution_id, full_name, phone, email) VALUES
    (1, 1, 'Grace Wanjiku', '+254700100001', 'grace.wanjiku@uonbi.ac.ke'),  -- University of Nairobi
    (2, 2, 'Peter Mwangi', '+254700100002', 'p.mwangi@ku.ac.ke'),  -- Kenyatta University
    (3, 3, 'Faith Njeri', '+254700100003', 'faith.njeri@jkuat.ac.ke'),  -- Jomo Kenyatta University of Agriculture and Technology
    (4, 4, 'Daniel Kiptoo', '+254700100004', 'daniel.kiptoo@egerton.ac.ke'),  -- Egerton University
    (5, 5, 'Achieng Otieno', '+254700100005', 'a.otieno@maseno.ac.ke'),  -- Maseno University
    (6, 6, 'Brian Kiplagat', '+254700100006', 'b.kiplagat@mu.ac.ke'),  -- Moi University
    (7, 7, 'Janet Chebet', '+254700100007', 'janet.chebet@uoeld.ac.ke'),  -- University of Eldoret
    (8, 8, 'Salim Juma', '+254700100008', 'salim.juma@pu.ac.ke'),  -- Pwani University
    (9, 9, 'Mercy Akinyi', '+254700100009', 'mercy.akinyi@tukenya.ac.ke'),  -- Technical University of Kenya
    (10, 10, 'Kevin Mutua', '+254700100010', 'kevin.mutua@strathmore.edu'),  -- Strathmore University
    (11, 11, 'Samuel Kariuki', '+254700100011', 's.kariuki@alliancehighschool.ac.ke'),  -- Alliance High School
    (12, 12, 'Lydia Wambui', '+254700100012', 'lydia.wambui@kenyahigh.ac.ke'),  -- The Kenya High School
    (13, 13, 'Joseph Maina', '+254700100013', 'j.maina@manguhigh.com'),  -- Mangu High School
    (14, 14, 'Esther Naliaka', '+254700100014', 'esther.naliaka@stareheboys.org'),  -- Starehe Boys Centre and School
    (15, 15, 'Mary Wairimu', '+254700100015', 'mary.wairimu@loreto-limuru.sc.ke'),  -- Loreto High School Limuru
    (16, 16, 'George Ouma', '+254700100016', 'g.ouma@masenoschool.sc.ke'),  -- Maseno School
    (17, 17, 'David Sang', '+254700100017', 'd.sang@kapsabetboys.sc.ke'),  -- Kapsabet Boys High School
    (18, 18, 'Alice Chepngeno', '+254700100018', 'alice.chepngeno@nakuruhigh.sc.ke'),  -- Nakuru High School
    (19, 19, 'Rose Atieno', '+254700100019', 'rose.atieno@kmtc.ac.ke'),  -- Kenya Medical Training College
    (20, 20, 'Martin Karanja', '+254700100020', 'm.karanja@kihbt.ac.ke'),  -- Kenya Institute of Highways and Building Technology
    (21, 21, 'Hassan Noor', '+254700100021', 'h.noor@utalii.ac.ke'),  -- Kenya Utalii College
    (22, 22, 'Lucy Nyambura', '+254700100022', 'lucy.nyambura@ntti.ac.ke'),  -- Nairobi Technical Training Institute
    (23, 23, 'Peter Cheruiyot', '+254700100023', 'p.cheruiyot@rvist.ac.ke'),  -- Rift Valley Institute of Science and Technology
    (24, 24, 'Susan Auma', '+254700100024', 'susan.auma@kisumupoly.ac.ke'),  -- Kisumu National Polytechnic
    (25, 25, 'Ahmed Bakari', '+254700100025', 'a.bakari@mombasatti.ac.ke'),  -- Mombasa Technical Training Institute
    (26, 26, 'Emily Jepkosgei', '+254700100026', 'emily.jepkosgei@tenp.ac.ke'),  -- Eldoret National Polytechnic
    (27, 27, 'Patrick Kimani', '+254700100027', 'p.kimani@thikatechnical.ac.ke'),  -- Thika Technical Training Institute
    (28, 28, 'Naomi Wekesa', '+254700100028', 'naomi.wekesa@kimc.ac.ke'),  -- Kenya Institute of Mass Communication
    (29, 29, 'Ruth Adhiambo', '+254700100029', 'ruth.adhiambo@example.org'),  -- Kibera Hill Primary School
    (30, 30, 'John Odhiambo', '+254700100030', 'john.odhiambo@example.org'),  -- Lakeview Primary School
    (31, 31, 'Zawadi Mwakio', '+254700100031', 'zawadi.mwakio@example.org'),  -- Mwatate Junior School
    (32, 32, 'Tom Kamau', '+254700100032', 'tom.kamau@example.org'),  -- Ridgeway Junior School
    (33, 33, 'Lucy Achieng', '+254700100033', 'lucy.achieng@example.org'),  -- Olympic Primary School
    (34, 34, 'Samuel Kamau', '+254700100034', 'samuel.kamau@example.org'),  -- Moi Avenue Primary School
    (35, 35, 'Esther Wambui', '+254700100035', 'esther.wambui@example.org'),  -- Kilimani Junior School
    (36, 36, 'Agnes Mutua', '+254700100036', 'agnes.mutua@example.org'),  -- Precious Blood Riruta
    (37, 37, 'Joseph Maina', '+254700100037', 'joseph.maina@example.org'),  -- Nyeri Junior School
    (38, 38, 'Purity Nduta', '+254700100038', 'purity.nduta@example.org'),  -- Thika Road Junior School
    (39, 39, 'Paul Musyoka', '+254700100039', 'paul.musyoka@example.org'),  -- Machakos School
    (40, 40, 'Wycliffe Wanyama', '+254700100040', 'wycliffe.wanyama@example.org'),  -- Kakamega School
    (41, 41, 'Catherine Kendi', '+254700100041', 'catherine.kendi@example.org'),  -- Meru National Polytechnic
    (42, 42, 'George Nyakundi', '+254700100042', 'george.nyakundi@example.org'),  -- Kisii National Polytechnic
    (43, 43, 'Mary Nafula', '+254700100043', 'mary.nafula@example.org'),  -- Bungoma Primary School
    (44, 44, 'Abdi Hassan', '+254700100044', 'abdi.hassan@example.org'),  -- Garissa Junior School
    (45, 45, 'Ann Wanjiru', '+254700100045', 'ann.wanjiru@example.org'),  -- Embu Junior School
    (46, 46, 'Francis Gitau', '+254700100046', 'francis.gitau@example.org'),  -- Nyeri National Polytechnic
    (47, 47, 'Rehema Kahindi', '+254700100047', 'rehema.kahindi@example.org'),  -- Malindi Junior School
    (48, 48, 'Kevin Wekesa', '+254700100048', 'kevin.wekesa@example.org'),  -- Kitale Primary School
    (49, 49, 'Neema Mwangeka', '+254700100049', 'neema.mwangeka@example.org'),  -- Voi Primary School
    (50, 50, 'Halima Abdi', '+254700100050', 'halima.abdi@example.org'),  -- Isiolo Girls High School
    (51, 51, 'Dennis Kariuki', '+254700100051', 'dennis.kariuki@example.org'),  -- Naivasha Junior School
    (52, 52, 'Lilian Naserian', '+254700100052', 'lilian.naserian@example.org');  -- Kajiado Primary School

-- 5. Site visits (is_ready is true only with computers and a LAN; the latest visit counts)
INSERT INTO readiness_assessments (assessment_id, institution_id, visit_date, user_count, has_computers, has_lan, is_ready) VALUES
    (1, 1, '2026-08-17', 1200, TRUE, TRUE, TRUE),  -- University of Nairobi
    (2, 2, '2026-08-17', 1200, TRUE, TRUE, TRUE),  -- Kenyatta University
    (3, 3, '2026-08-17', 1200, TRUE, TRUE, TRUE),  -- Jomo Kenyatta University of Agriculture and Technology
    (4, 4, '2026-08-17', 1200, TRUE, TRUE, TRUE),  -- Egerton University
    (5, 5, '2026-08-17', 1200, TRUE, TRUE, TRUE),  -- Maseno University
    (6, 6, '2026-08-17', 1200, TRUE, TRUE, TRUE),  -- Moi University
    (7, 7, '2026-08-17', 1200, TRUE, TRUE, TRUE),  -- University of Eldoret
    (8, 8, '2026-08-17', 1200, TRUE, TRUE, TRUE),  -- Pwani University
    (9, 9, '2026-08-17', 1200, TRUE, TRUE, TRUE),  -- Technical University of Kenya
    (10, 10, '2026-08-17', 1200, TRUE, TRUE, TRUE),  -- Strathmore University
    (11, 11, '2026-08-17', 450, FALSE, FALSE, FALSE),  -- Alliance High School, not ready
    (12, 12, '2026-08-17', 450, TRUE, TRUE, TRUE),  -- The Kenya High School
    (13, 13, '2026-08-17', 450, TRUE, TRUE, TRUE),  -- Mangu High School
    (14, 14, '2026-08-17', 450, TRUE, TRUE, TRUE),  -- Starehe Boys Centre and School
    (15, 15, '2026-08-17', 450, TRUE, TRUE, TRUE),  -- Loreto High School Limuru
    (16, 16, '2026-08-17', 450, TRUE, TRUE, TRUE),  -- Maseno School
    (17, 17, '2026-08-17', 450, TRUE, TRUE, TRUE),  -- Kapsabet Boys High School
    (18, 18, '2026-08-17', 450, TRUE, TRUE, TRUE),  -- Nakuru High School
    (19, 19, '2026-08-17', 700, TRUE, FALSE, FALSE),  -- Kenya Medical Training College, not ready
    (20, 20, '2026-08-17', 700, TRUE, TRUE, TRUE),  -- Kenya Institute of Highways and Building Technology
    (21, 21, '2026-08-17', 700, TRUE, TRUE, TRUE),  -- Kenya Utalii College
    (22, 22, '2026-08-17', 700, TRUE, TRUE, TRUE),  -- Nairobi Technical Training Institute
    (23, 23, '2026-08-17', 700, TRUE, TRUE, TRUE),  -- Rift Valley Institute of Science and Technology
    (24, 24, '2026-08-17', 700, TRUE, TRUE, TRUE),  -- Kisumu National Polytechnic
    (25, 25, '2026-08-17', 700, FALSE, TRUE, FALSE),  -- Mombasa Technical Training Institute, not ready
    (26, 26, '2026-08-17', 700, TRUE, TRUE, TRUE),  -- Eldoret National Polytechnic
    (27, 27, '2026-08-17', 700, TRUE, TRUE, TRUE),  -- Thika Technical Training Institute
    (28, 28, '2026-08-17', 700, FALSE, FALSE, FALSE),  -- Kenya Institute of Mass Communication, not ready
    (29, 29, '2026-08-17', 300, FALSE, FALSE, FALSE),  -- Kibera Hill Primary School, not ready
    (30, 30, '2026-08-17', 320, TRUE, TRUE, TRUE),  -- Lakeview Primary School
    (31, 31, '2026-08-17', 350, TRUE, TRUE, TRUE),  -- Mwatate Junior School
    (32, 32, '2026-08-17', 280, TRUE, FALSE, FALSE),  -- Ridgeway Junior School, not ready
    (33, 11, '2026-08-26', 450, TRUE, TRUE, TRUE),  -- Alliance High School: follow-up visit
    (34, 19, '2026-08-26', 700, TRUE, TRUE, TRUE),  -- Kenya Medical Training College: follow-up visit
    (35, 25, '2026-08-26', 700, TRUE, TRUE, TRUE),  -- Mombasa Technical Training Institute: follow-up visit
    (36, 29, '2026-08-26', 300, TRUE, TRUE, TRUE),  -- Kibera Hill Primary School: follow-up visit
    (37, 33, '2026-08-03', 300, TRUE, TRUE, TRUE),  -- Olympic Primary School
    (38, 34, '2026-08-03', 450, TRUE, TRUE, TRUE),  -- Moi Avenue Primary School
    (39, 35, '2026-08-04', 320, TRUE, TRUE, TRUE),  -- Kilimani Junior School
    (40, 36, '2026-08-04', 600, TRUE, TRUE, TRUE),  -- Precious Blood Riruta
    (41, 37, '2026-08-05', 280, TRUE, TRUE, TRUE),  -- Nyeri Junior School
    (42, 38, '2026-08-20', 260, FALSE, FALSE, FALSE),  -- Thika Road Junior School, not ready
    (43, 39, '2026-08-21', 850, TRUE, FALSE, FALSE),  -- Machakos School, not ready
    (44, 40, '2026-08-22', 900, TRUE, TRUE, TRUE),  -- Kakamega School
    (45, 41, '2026-08-24', 900, FALSE, TRUE, FALSE),  -- Meru National Polytechnic, not ready
    (46, 38, '2026-09-01', 260, TRUE, TRUE, TRUE),  -- Thika Road Junior School: follow-up visit
    (47, 39, '2026-09-02', 850, TRUE, TRUE, TRUE),  -- Machakos School: follow-up visit
    (48, 41, '2026-09-05', 900, TRUE, TRUE, TRUE),  -- Meru National Polytechnic: follow-up visit
    (49, 42, '2026-09-08', 800, TRUE, TRUE, TRUE),  -- Kisii National Polytechnic
    (50, 43, '2026-09-11', 420, FALSE, FALSE, FALSE),  -- Bungoma Primary School, not ready
    (51, 44, '2026-09-18', 250, TRUE, TRUE, TRUE),  -- Garissa Junior School
    (52, 43, '2026-09-22', 420, TRUE, TRUE, TRUE),  -- Bungoma Primary School: follow-up visit
    (53, 45, '2026-10-09', 300, TRUE, FALSE, FALSE),  -- Embu Junior School, not ready
    (54, 46, '2026-10-15', 750, FALSE, TRUE, FALSE),  -- Nyeri National Polytechnic, not ready
    (55, 45, '2026-10-20', 300, TRUE, TRUE, TRUE),  -- Embu Junior School: follow-up visit
    (56, 46, '2026-10-22', 750, TRUE, TRUE, TRUE),  -- Nyeri National Polytechnic: follow-up visit
    (57, 47, '2026-11-13', 300, TRUE, TRUE, TRUE),  -- Malindi Junior School
    (58, 48, '2026-11-25', 380, TRUE, TRUE, TRUE),  -- Kitale Primary School
    (59, 49, '2026-12-04', 350, FALSE, FALSE, FALSE),  -- Voi Primary School, not ready
    (60, 50, '2026-12-07', 500, TRUE, TRUE, TRUE);  -- Isiolo Girls High School

-- 6. Equipment orders (tier_id is NULL when only computers are bought)
INSERT INTO equipment_orders (order_id, institution_id, tier_id, computer_qty, computer_cost, lan_cost, total_cost, order_date) VALUES
    (1, 11, 2, 20, 800000.00, 20000.00, 820000.00, '2026-08-19'),  -- Alliance High School
    (2, 19, 3, 0, 0.00, 30000.00, 30000.00, '2026-08-19'),  -- Kenya Medical Training College
    (3, 25, NULL, 15, 600000.00, 0.00, 600000.00, '2026-08-19'),  -- Mombasa Technical Training Institute
    (4, 29, 1, 5, 200000.00, 10000.00, 210000.00, '2026-08-19'),  -- Kibera Hill Primary School
    (5, 38, 1, 8, 320000.00, 10000.00, 330000.00, '2026-08-20'),  -- Thika Road Junior School
    (6, 39, 4, 0, 0.00, 40000.00, 40000.00, '2026-08-21'),  -- Machakos School
    (7, 41, NULL, 25, 1000000.00, 0.00, 1000000.00, '2026-08-24'),  -- Meru National Polytechnic
    (8, 43, 2, 6, 240000.00, 20000.00, 260000.00, '2026-09-11'),  -- Bungoma Primary School
    (9, 45, 3, 0, 0.00, 30000.00, 30000.00, '2026-10-09'),  -- Embu Junior School
    (10, 46, NULL, 12, 480000.00, 0.00, 480000.00, '2026-10-15'),  -- Nyeri National Polytechnic
    (11, 49, 1, 10, 400000.00, 10000.00, 410000.00, '2026-12-04');  -- Voi Primary School

-- 7. Installations (KSh 10,000 each, recorded when the installation fee is paid)
INSERT INTO installations (installation_id, institution_id, fee, installed_on) VALUES
    (1, 1, 10000.00, '2026-08-24'),  -- University of Nairobi
    (2, 2, 10000.00, '2026-08-24'),  -- Kenyatta University
    (3, 3, 10000.00, '2026-08-24'),  -- Jomo Kenyatta University of Agriculture and Technology
    (4, 4, 10000.00, '2026-08-24'),  -- Egerton University
    (5, 5, 10000.00, '2026-08-24'),  -- Maseno University
    (6, 6, 10000.00, '2026-08-24'),  -- Moi University
    (7, 7, 10000.00, '2026-08-24'),  -- University of Eldoret
    (8, 8, 10000.00, '2026-08-24'),  -- Pwani University
    (9, 9, 10000.00, '2026-08-24'),  -- Technical University of Kenya
    (10, 10, 10000.00, '2026-08-24'),  -- Strathmore University
    (11, 11, 10000.00, '2026-08-28'),  -- Alliance High School
    (12, 12, 10000.00, '2026-08-24'),  -- The Kenya High School
    (13, 13, 10000.00, '2026-08-24'),  -- Mangu High School
    (14, 14, 10000.00, '2026-08-24'),  -- Starehe Boys Centre and School
    (15, 15, 10000.00, '2026-08-24'),  -- Loreto High School Limuru
    (16, 16, 10000.00, '2026-08-24'),  -- Maseno School
    (17, 17, 10000.00, '2026-08-24'),  -- Kapsabet Boys High School
    (18, 18, 10000.00, '2026-08-24'),  -- Nakuru High School
    (19, 19, 10000.00, '2026-08-28'),  -- Kenya Medical Training College
    (20, 20, 10000.00, '2026-08-24'),  -- Kenya Institute of Highways and Building Technology
    (21, 21, 10000.00, '2026-08-24'),  -- Kenya Utalii College
    (22, 22, 10000.00, '2026-08-24'),  -- Nairobi Technical Training Institute
    (23, 23, 10000.00, '2026-08-24'),  -- Rift Valley Institute of Science and Technology
    (24, 24, 10000.00, '2026-08-24'),  -- Kisumu National Polytechnic
    (25, 25, 10000.00, '2026-08-28'),  -- Mombasa Technical Training Institute
    (26, 26, 10000.00, '2026-08-24'),  -- Eldoret National Polytechnic
    (27, 27, 10000.00, '2026-08-24'),  -- Thika Technical Training Institute
    (28, 29, 10000.00, '2026-08-28'),  -- Kibera Hill Primary School
    (29, 30, 10000.00, '2026-08-24'),  -- Lakeview Primary School
    (30, 31, 10000.00, '2026-08-24'),  -- Mwatate Junior School
    (31, 33, 10000.00, '2026-08-05'),  -- Olympic Primary School
    (32, 34, 10000.00, '2026-08-05'),  -- Moi Avenue Primary School
    (33, 35, 10000.00, '2026-08-06'),  -- Kilimani Junior School
    (34, 36, 10000.00, '2026-08-06'),  -- Precious Blood Riruta
    (35, 37, 10000.00, '2026-08-07'),  -- Nyeri Junior School
    (36, 40, 10000.00, '2026-08-25'),  -- Kakamega School
    (37, 38, 10000.00, '2026-09-03'),  -- Thika Road Junior School
    (38, 39, 10000.00, '2026-09-04'),  -- Machakos School
    (39, 41, 10000.00, '2026-09-08'),  -- Meru National Polytechnic
    (40, 42, 10000.00, '2026-09-10'),  -- Kisii National Polytechnic
    (41, 44, 10000.00, '2026-09-21'),  -- Garissa Junior School
    (42, 43, 10000.00, '2026-09-24'),  -- Bungoma Primary School
    (43, 45, 10000.00, '2026-10-22'),  -- Embu Junior School
    (44, 46, 10000.00, '2026-10-26'),  -- Nyeri National Polytechnic
    (45, 47, 10000.00, '2026-11-18'),  -- Malindi Junior School
    (46, 48, 10000.00, '2026-11-28'),  -- Kitale Primary School
    (47, 50, 10000.00, '2026-12-09');  -- Isiolo Girls High School

-- 8. Subscriptions (plan_id 1..5 = 4, 10, 20, 25, 50 Mbps; plan_id is the plan held now)
INSERT INTO subscriptions (subscription_id, institution_id, plan_id, start_date, status) VALUES
    (1, 1, 5, '2026-09-01', 'active'),  -- subscription 1: University of Nairobi, 50 Mbps
    (2, 2, 5, '2026-09-01', 'active'),  -- subscription 2: Kenyatta University, 50 Mbps
    (3, 3, 5, '2026-09-01', 'active'),  -- subscription 3: Jomo Kenyatta University of Agriculture and Technology, 50 Mbps
    (4, 4, 5, '2026-09-01', 'active'),  -- subscription 4: Egerton University, 50 Mbps
    (5, 5, 5, '2026-09-01', 'active'),  -- subscription 5: Maseno University, 50 Mbps
    (6, 6, 5, '2026-09-01', 'disconnected'),  -- subscription 6: Moi University, 50 Mbps
    (7, 7, 5, '2026-09-01', 'active'),  -- subscription 7: University of Eldoret, 50 Mbps
    (8, 8, 5, '2026-09-01', 'active'),  -- subscription 8: Pwani University, 50 Mbps
    (9, 9, 5, '2026-09-01', 'active'),  -- subscription 9: Technical University of Kenya, 50 Mbps
    (10, 10, 5, '2026-09-01', 'active'),  -- subscription 10: Strathmore University, 50 Mbps
    (11, 11, 4, '2026-09-01', 'active'),  -- subscription 11: Alliance High School, 25 Mbps
    (12, 12, 3, '2026-09-01', 'active'),  -- subscription 12: The Kenya High School, 20 Mbps
    (13, 13, 2, '2026-09-01', 'active'),  -- subscription 13: Mangu High School, 10 Mbps
    (14, 14, 2, '2026-09-01', 'active'),  -- subscription 14: Starehe Boys Centre and School, 10 Mbps
    (15, 15, 2, '2026-09-01', 'active'),  -- subscription 15: Loreto High School Limuru, 10 Mbps
    (16, 16, 2, '2026-09-01', 'active'),  -- subscription 16: Maseno School, 10 Mbps
    (17, 17, 2, '2026-09-01', 'active'),  -- subscription 17: Kapsabet Boys High School, 10 Mbps
    (18, 18, 2, '2026-09-01', 'disconnected'),  -- subscription 18: Nakuru High School, 10 Mbps
    (19, 19, 5, '2026-09-01', 'active'),  -- subscription 19: Kenya Medical Training College, 50 Mbps
    (20, 20, 3, '2026-09-01', 'active'),  -- subscription 20: Kenya Institute of Highways and Building Technology, 20 Mbps
    (21, 21, 3, '2026-09-01', 'active'),  -- subscription 21: Kenya Utalii College, 20 Mbps
    (22, 22, 3, '2026-09-01', 'active'),  -- subscription 22: Nairobi Technical Training Institute, 20 Mbps
    (23, 23, 3, '2026-09-01', 'active'),  -- subscription 23: Rift Valley Institute of Science and Technology, 20 Mbps
    (24, 24, 3, '2026-09-01', 'active'),  -- subscription 24: Kisumu National Polytechnic, 20 Mbps
    (25, 25, 3, '2026-09-01', 'active'),  -- subscription 25: Mombasa Technical Training Institute, 20 Mbps
    (26, 26, 3, '2026-09-01', 'active'),  -- subscription 26: Eldoret National Polytechnic, 20 Mbps
    (27, 27, 3, '2026-09-01', 'active'),  -- subscription 27: Thika Technical Training Institute, 20 Mbps
    (28, 29, 1, '2026-09-01', 'active'),  -- subscription 28: Kibera Hill Primary School, 4 Mbps
    (29, 30, 2, '2026-09-01', 'active'),  -- subscription 29: Lakeview Primary School, 10 Mbps
    (30, 31, 2, '2026-09-01', 'active'),  -- subscription 30: Mwatate Junior School, 10 Mbps
    (31, 33, 1, '2026-08-07', 'disconnected'),  -- subscription 31: Olympic Primary School, 4 Mbps
    (32, 34, 1, '2026-08-07', 'active'),  -- subscription 32: Moi Avenue Primary School, 4 Mbps
    (33, 35, 3, '2026-08-08', 'active'),  -- subscription 33: Kilimani Junior School, 20 Mbps
    (34, 36, 4, '2026-08-08', 'active'),  -- subscription 34: Precious Blood Riruta, 25 Mbps
    (35, 37, 2, '2026-08-10', 'active'),  -- subscription 35: Nyeri Junior School, 10 Mbps
    (36, 38, 1, '2026-09-15', 'active'),  -- subscription 36: Thika Road Junior School, 4 Mbps
    (37, 39, 3, '2026-09-15', 'disconnected'),  -- subscription 37: Machakos School, 20 Mbps
    (38, 40, 3, '2026-09-15', 'active'),  -- subscription 38: Kakamega School, 20 Mbps
    (39, 41, 5, '2026-09-15', 'active'),  -- subscription 39: Meru National Polytechnic, 50 Mbps
    (40, 42, 3, '2026-10-01', 'active'),  -- subscription 40: Kisii National Polytechnic, 20 Mbps
    (41, 43, 2, '2026-10-01', 'active'),  -- subscription 41: Bungoma Primary School, 10 Mbps
    (42, 44, 1, '2026-10-05', 'active'),  -- subscription 42: Garissa Junior School, 4 Mbps
    (43, 45, 2, '2026-11-01', 'active'),  -- subscription 43: Embu Junior School, 10 Mbps
    (44, 46, 3, '2026-11-02', 'active'),  -- subscription 44: Nyeri National Polytechnic, 20 Mbps
    (45, 47, 2, '2026-12-01', 'active');  -- subscription 45: Malindi Junior School, 10 Mbps

-- 9. Upgrades (10 percent off the new plan, in the upgrade month only)
INSERT INTO upgrades (upgrade_id, subscription_id, old_plan_id, new_plan_id, discount_rate, upgraded_on) VALUES
    (1, 11, 2, 4, 0.10, '2026-10-01'),  -- Alliance High School: 10 to 25 Mbps
    (2, 19, 3, 5, 0.10, '2026-10-01'),  -- Kenya Medical Training College: 20 to 50 Mbps
    (3, 30, 1, 2, 0.10, '2026-11-05'),  -- Mwatate Junior School: 4 to 10 Mbps
    (4, 33, 2, 3, 0.10, '2026-08-20'),  -- Kilimani Junior School: 10 to 20 Mbps
    (5, 34, 2, 4, 0.10, '2026-09-02'),  -- Precious Blood Riruta: 10 to 25 Mbps
    (6, 35, 1, 2, 0.10, '2026-09-03'),  -- Nyeri Junior School: 4 to 10 Mbps
    (7, 38, 2, 3, 0.10, '2026-10-02'),  -- Kakamega School: 10 to 20 Mbps
    (8, 41, 1, 2, 0.10, '2026-11-02'),  -- Bungoma Primary School: 4 to 10 Mbps
    (9, 39, 4, 5, 0.10, '2026-11-03'),  -- Meru National Polytechnic: 25 to 50 Mbps
    (10, 12, 2, 3, 0.10, '2026-12-01'),  -- The Kenya High School: 10 to 20 Mbps
    (11, 29, 1, 2, 0.10, '2026-12-02'),  -- Lakeview Primary School: 4 to 10 Mbps
    (12, 45, 1, 2, 0.10, '2026-12-03');  -- Malindi Junior School: 4 to 10 Mbps

-- 10. Payments, in the order they were made
INSERT INTO payments (payment_id, institution_id, payment_type, amount, paid_on, billing_month) VALUES
    (1, 1, 'registration', 8500.00, '2026-08-03', NULL),  -- registration: University of Nairobi
    (2, 2, 'registration', 8500.00, '2026-08-03', NULL),  -- registration: Kenyatta University
    (3, 3, 'registration', 8500.00, '2026-08-03', NULL),  -- registration: Jomo Kenyatta University of Agriculture and Technology
    (4, 4, 'registration', 8500.00, '2026-08-04', NULL),  -- registration: Egerton University
    (5, 5, 'registration', 8500.00, '2026-08-04', NULL),  -- registration: Maseno University
    (6, 6, 'registration', 8500.00, '2026-08-04', NULL),  -- registration: Moi University
    (7, 7, 'registration', 8500.00, '2026-08-05', NULL),  -- registration: University of Eldoret
    (8, 8, 'registration', 8500.00, '2026-08-05', NULL),  -- registration: Pwani University
    (9, 9, 'registration', 8500.00, '2026-08-05', NULL),  -- registration: Technical University of Kenya
    (10, 10, 'registration', 8500.00, '2026-08-06', NULL),  -- registration: Strathmore University
    (11, 11, 'registration', 8500.00, '2026-08-06', NULL),  -- registration: Alliance High School
    (12, 12, 'registration', 8500.00, '2026-08-06', NULL),  -- registration: The Kenya High School
    (13, 13, 'registration', 8500.00, '2026-08-07', NULL),  -- registration: Mangu High School
    (14, 14, 'registration', 8500.00, '2026-08-07', NULL),  -- registration: Starehe Boys Centre and School
    (15, 15, 'registration', 8500.00, '2026-08-07', NULL),  -- registration: Loreto High School Limuru
    (16, 16, 'registration', 8500.00, '2026-08-08', NULL),  -- registration: Maseno School
    (17, 17, 'registration', 8500.00, '2026-08-08', NULL),  -- registration: Kapsabet Boys High School
    (18, 18, 'registration', 8500.00, '2026-08-08', NULL),  -- registration: Nakuru High School
    (19, 19, 'registration', 8500.00, '2026-08-09', NULL),  -- registration: Kenya Medical Training College
    (20, 20, 'registration', 8500.00, '2026-08-09', NULL),  -- registration: Kenya Institute of Highways and Building Technology
    (21, 21, 'registration', 8500.00, '2026-08-09', NULL),  -- registration: Kenya Utalii College
    (22, 22, 'registration', 8500.00, '2026-08-10', NULL),  -- registration: Nairobi Technical Training Institute
    (23, 23, 'registration', 8500.00, '2026-08-10', NULL),  -- registration: Rift Valley Institute of Science and Technology
    (24, 24, 'registration', 8500.00, '2026-08-10', NULL),  -- registration: Kisumu National Polytechnic
    (25, 25, 'registration', 8500.00, '2026-08-11', NULL),  -- registration: Mombasa Technical Training Institute
    (26, 26, 'registration', 8500.00, '2026-08-11', NULL),  -- registration: Eldoret National Polytechnic
    (27, 27, 'registration', 8500.00, '2026-08-11', NULL),  -- registration: Thika Technical Training Institute
    (28, 28, 'registration', 8500.00, '2026-08-12', NULL),  -- registration: Kenya Institute of Mass Communication
    (29, 29, 'registration', 8500.00, '2026-08-12', NULL),  -- registration: Kibera Hill Primary School
    (30, 30, 'registration', 8500.00, '2026-08-12', NULL),  -- registration: Lakeview Primary School
    (31, 31, 'registration', 8500.00, '2026-08-13', NULL),  -- registration: Mwatate Junior School
    (32, 32, 'registration', 8500.00, '2026-08-13', NULL),  -- registration: Ridgeway Junior School
    (33, 1, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: University of Nairobi
    (34, 2, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Kenyatta University
    (35, 3, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Jomo Kenyatta University of Agriculture and Technology
    (36, 4, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Egerton University
    (37, 5, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Maseno University
    (38, 6, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Moi University
    (39, 7, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: University of Eldoret
    (40, 8, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Pwani University
    (41, 9, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Technical University of Kenya
    (42, 10, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Strathmore University
    (43, 11, 'installation', 10000.00, '2026-08-28', NULL),  -- installation: Alliance High School
    (44, 12, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: The Kenya High School
    (45, 13, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Mangu High School
    (46, 14, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Starehe Boys Centre and School
    (47, 15, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Loreto High School Limuru
    (48, 16, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Maseno School
    (49, 17, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Kapsabet Boys High School
    (50, 18, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Nakuru High School
    (51, 19, 'installation', 10000.00, '2026-08-28', NULL),  -- installation: Kenya Medical Training College
    (52, 20, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Kenya Institute of Highways and Building Technology
    (53, 21, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Kenya Utalii College
    (54, 22, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Nairobi Technical Training Institute
    (55, 23, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Rift Valley Institute of Science and Technology
    (56, 24, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Kisumu National Polytechnic
    (57, 25, 'installation', 10000.00, '2026-08-28', NULL),  -- installation: Mombasa Technical Training Institute
    (58, 26, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Eldoret National Polytechnic
    (59, 27, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Thika Technical Training Institute
    (60, 29, 'installation', 10000.00, '2026-08-28', NULL),  -- installation: Kibera Hill Primary School
    (61, 30, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Lakeview Primary School
    (62, 31, 'installation', 10000.00, '2026-08-24', NULL),  -- installation: Mwatate Junior School
    (63, 20, 'monthly', 3500.00, '2026-09-05', '2026-09'),  -- 2026-09: Kenya Institute of Highways and Building Technology
    (64, 1, 'monthly', 7000.00, '2026-09-06', '2026-09'),  -- 2026-09: University of Nairobi
    (65, 21, 'monthly', 3500.00, '2026-09-06', '2026-09'),  -- 2026-09: Kenya Utalii College
    (66, 2, 'monthly', 7000.00, '2026-09-07', '2026-09'),  -- 2026-09: Kenyatta University
    (67, 22, 'monthly', 3500.00, '2026-09-07', '2026-09'),  -- 2026-09: Nairobi Technical Training Institute
    (68, 3, 'monthly', 7000.00, '2026-09-08', '2026-09'),  -- 2026-09: Jomo Kenyatta University of Agriculture and Technology
    (69, 23, 'monthly', 3500.00, '2026-09-08', '2026-09'),  -- 2026-09: Rift Valley Institute of Science and Technology
    (70, 24, 'monthly', 3500.00, '2026-09-09', '2026-09'),  -- 2026-09: Kisumu National Polytechnic
    (71, 5, 'monthly', 7000.00, '2026-09-10', '2026-09'),  -- 2026-09: Maseno University
    (72, 25, 'monthly', 3500.00, '2026-09-10', '2026-09'),  -- 2026-09: Mombasa Technical Training Institute
    (73, 6, 'monthly', 7000.00, '2026-09-11', '2026-09'),  -- 2026-09: Moi University
    (74, 26, 'monthly', 3500.00, '2026-09-11', '2026-09'),  -- 2026-09: Eldoret National Polytechnic
    (75, 7, 'monthly', 7000.00, '2026-09-12', '2026-09'),  -- 2026-09: University of Eldoret
    (76, 27, 'monthly', 3500.00, '2026-09-12', '2026-09'),  -- 2026-09: Thika Technical Training Institute
    (77, 8, 'monthly', 7000.00, '2026-09-13', '2026-09'),  -- 2026-09: Pwani University
    (78, 9, 'monthly', 7000.00, '2026-09-14', '2026-09'),  -- 2026-09: Technical University of Kenya
    (79, 10, 'monthly', 7000.00, '2026-09-15', '2026-09'),  -- 2026-09: Strathmore University
    (80, 11, 'monthly', 2000.00, '2026-09-16', '2026-09'),  -- 2026-09: Alliance High School
    (81, 31, 'monthly', 1200.00, '2026-09-16', '2026-09'),  -- 2026-09: Mwatate Junior School
    (82, 12, 'monthly', 2000.00, '2026-09-17', '2026-09'),  -- 2026-09: The Kenya High School
    (83, 13, 'monthly', 2000.00, '2026-09-18', '2026-09'),  -- 2026-09: Mangu High School
    (84, 14, 'monthly', 2000.00, '2026-09-19', '2026-09'),  -- 2026-09: Starehe Boys Centre and School
    (85, 15, 'monthly', 2000.00, '2026-09-20', '2026-09'),  -- 2026-09: Loreto High School Limuru
    (86, 17, 'monthly', 2000.00, '2026-09-22', '2026-09'),  -- 2026-09: Kapsabet Boys High School
    (87, 19, 'monthly', 3500.00, '2026-09-24', '2026-09'),  -- 2026-09: Kenya Medical Training College
    (88, 30, 'monthly', 1380.00, '2026-10-03', '2026-09'),  -- 2026-09 late, bill + fine: Lakeview Primary School
    (89, 16, 'monthly', 2300.00, '2026-10-05', '2026-09'),  -- 2026-09 late, bill + fine: Maseno School
    (90, 4, 'monthly', 8050.00, '2026-10-14', '2026-09'),  -- 2026-09 late, bill + fine: Egerton University
    (91, 4, 'reconnection', 1000.00, '2026-10-14', '2026-09'),  -- reconnection (2026-09 bill): Egerton University
    (92, 29, 'monthly', 1380.00, '2026-10-20', '2026-09'),  -- 2026-09 late, bill + fine: Kibera Hill Primary School
    (93, 29, 'reconnection', 1000.00, '2026-10-20', '2026-09'),  -- reconnection (2026-09 bill): Kibera Hill Primary School
    (94, 20, 'monthly', 3500.00, '2026-10-05', '2026-10'),  -- 2026-10: Kenya Institute of Highways and Building Technology
    (95, 1, 'monthly', 7000.00, '2026-10-06', '2026-10'),  -- 2026-10: University of Nairobi
    (96, 2, 'monthly', 7000.00, '2026-10-07', '2026-10'),  -- 2026-10: Kenyatta University
    (97, 22, 'monthly', 3500.00, '2026-10-07', '2026-10'),  -- 2026-10: Nairobi Technical Training Institute
    (98, 3, 'monthly', 7000.00, '2026-10-08', '2026-10'),  -- 2026-10: Jomo Kenyatta University of Agriculture and Technology
    (99, 23, 'monthly', 3500.00, '2026-10-08', '2026-10'),  -- 2026-10: Rift Valley Institute of Science and Technology
    (100, 5, 'monthly', 7000.00, '2026-10-10', '2026-10'),  -- 2026-10: Maseno University
    (101, 25, 'monthly', 3500.00, '2026-10-10', '2026-10'),  -- 2026-10: Mombasa Technical Training Institute
    (102, 26, 'monthly', 3500.00, '2026-10-11', '2026-10'),  -- 2026-10: Eldoret National Polytechnic
    (103, 7, 'monthly', 7000.00, '2026-10-12', '2026-10'),  -- 2026-10: University of Eldoret
    (104, 27, 'monthly', 3500.00, '2026-10-12', '2026-10'),  -- 2026-10: Thika Technical Training Institute
    (105, 9, 'monthly', 7000.00, '2026-10-14', '2026-10'),  -- 2026-10: Technical University of Kenya
    (106, 10, 'monthly', 7000.00, '2026-10-15', '2026-10'),  -- 2026-10: Strathmore University
    (107, 30, 'monthly', 1200.00, '2026-10-15', '2026-10'),  -- 2026-10: Lakeview Primary School
    (108, 11, 'monthly', 3600.00, '2026-10-16', '2026-10'),  -- 2026-10: Alliance High School
    (109, 12, 'monthly', 2000.00, '2026-10-17', '2026-10'),  -- 2026-10: The Kenya High School
    (110, 13, 'monthly', 2000.00, '2026-10-18', '2026-10'),  -- 2026-10: Mangu High School
    (111, 14, 'monthly', 2000.00, '2026-10-19', '2026-10'),  -- 2026-10: Starehe Boys Centre and School
    (112, 15, 'monthly', 2000.00, '2026-10-20', '2026-10'),  -- 2026-10: Loreto High School Limuru
    (113, 16, 'monthly', 2000.00, '2026-10-21', '2026-10'),  -- 2026-10: Maseno School
    (114, 17, 'monthly', 2000.00, '2026-10-22', '2026-10'),  -- 2026-10: Kapsabet Boys High School
    (115, 19, 'monthly', 6300.00, '2026-10-24', '2026-10'),  -- 2026-10: Kenya Medical Training College
    (116, 4, 'monthly', 7000.00, '2026-10-28', '2026-10'),  -- 2026-10: Egerton University
    (117, 29, 'monthly', 1200.00, '2026-10-30', '2026-10'),  -- 2026-10: Kibera Hill Primary School
    (118, 31, 'monthly', 1380.00, '2026-11-04', '2026-10'),  -- 2026-10 late, bill + fine: Mwatate Junior School
    (119, 24, 'monthly', 4025.00, '2026-11-06', '2026-10'),  -- 2026-10 late, bill + fine: Kisumu National Polytechnic
    (120, 8, 'monthly', 8050.00, '2026-11-13', '2026-10'),  -- 2026-10 late, bill + fine: Pwani University
    (121, 8, 'reconnection', 1000.00, '2026-11-13', '2026-10'),  -- reconnection (2026-10 bill): Pwani University
    (122, 21, 'monthly', 4025.00, '2026-11-20', '2026-10'),  -- 2026-10 late, bill + fine: Kenya Utalii College
    (123, 20, 'monthly', 3500.00, '2026-11-05', '2026-11'),  -- 2026-11: Kenya Institute of Highways and Building Technology
    (124, 1, 'monthly', 7000.00, '2026-11-06', '2026-11'),  -- 2026-11: University of Nairobi
    (125, 2, 'monthly', 7000.00, '2026-11-07', '2026-11'),  -- 2026-11: Kenyatta University
    (126, 22, 'monthly', 3500.00, '2026-11-07', '2026-11'),  -- 2026-11: Nairobi Technical Training Institute
    (127, 3, 'monthly', 7000.00, '2026-11-08', '2026-11'),  -- 2026-11: Jomo Kenyatta University of Agriculture and Technology
    (128, 23, 'monthly', 3500.00, '2026-11-08', '2026-11'),  -- 2026-11: Rift Valley Institute of Science and Technology
    (129, 24, 'monthly', 3500.00, '2026-11-09', '2026-11'),  -- 2026-11: Kisumu National Polytechnic
    (130, 5, 'monthly', 7000.00, '2026-11-10', '2026-11'),  -- 2026-11: Maseno University
    (131, 25, 'monthly', 3500.00, '2026-11-10', '2026-11'),  -- 2026-11: Mombasa Technical Training Institute
    (132, 26, 'monthly', 3500.00, '2026-11-11', '2026-11'),  -- 2026-11: Eldoret National Polytechnic
    (133, 7, 'monthly', 7000.00, '2026-11-12', '2026-11'),  -- 2026-11: University of Eldoret
    (134, 10, 'monthly', 7000.00, '2026-11-15', '2026-11'),  -- 2026-11: Strathmore University
    (135, 30, 'monthly', 1200.00, '2026-11-15', '2026-11'),  -- 2026-11: Lakeview Primary School
    (136, 11, 'monthly', 4000.00, '2026-11-16', '2026-11'),  -- 2026-11: Alliance High School
    (137, 12, 'monthly', 2000.00, '2026-11-17', '2026-11'),  -- 2026-11: The Kenya High School
    (138, 13, 'monthly', 2000.00, '2026-11-18', '2026-11'),  -- 2026-11: Mangu High School
    (139, 14, 'monthly', 2000.00, '2026-11-19', '2026-11'),  -- 2026-11: Starehe Boys Centre and School
    (140, 15, 'monthly', 2000.00, '2026-11-20', '2026-11'),  -- 2026-11: Loreto High School Limuru
    (141, 16, 'monthly', 2000.00, '2026-11-21', '2026-11'),  -- 2026-11: Maseno School
    (142, 17, 'monthly', 2000.00, '2026-11-22', '2026-11'),  -- 2026-11: Kapsabet Boys High School
    (143, 19, 'monthly', 7000.00, '2026-11-24', '2026-11'),  -- 2026-11: Kenya Medical Training College
    (144, 31, 'monthly', 1800.00, '2026-11-24', '2026-11'),  -- 2026-11: Mwatate Junior School
    (145, 29, 'monthly', 1200.00, '2026-11-25', '2026-11'),  -- 2026-11: Kibera Hill Primary School
    (146, 4, 'monthly', 7000.00, '2026-11-26', '2026-11'),  -- 2026-11: Egerton University
    (147, 8, 'monthly', 7000.00, '2026-11-27', '2026-11'),  -- 2026-11: Pwani University
    (148, 33, 'registration', 8500.00, '2026-08-01', NULL),  -- registration: Olympic Primary School
    (149, 34, 'registration', 8500.00, '2026-08-01', NULL),  -- registration: Moi Avenue Primary School
    (150, 35, 'registration', 8500.00, '2026-08-02', NULL),  -- registration: Kilimani Junior School
    (151, 36, 'registration', 8500.00, '2026-08-02', NULL),  -- registration: Precious Blood Riruta
    (152, 37, 'registration', 8500.00, '2026-08-03', NULL),  -- registration: Nyeri Junior School
    (153, 33, 'installation', 10000.00, '2026-08-05', NULL),  -- installation: Olympic Primary School
    (154, 34, 'installation', 10000.00, '2026-08-05', NULL),  -- installation: Moi Avenue Primary School
    (155, 35, 'installation', 10000.00, '2026-08-06', NULL),  -- installation: Kilimani Junior School
    (156, 36, 'installation', 10000.00, '2026-08-06', NULL),  -- installation: Precious Blood Riruta
    (157, 37, 'installation', 10000.00, '2026-08-07', NULL),  -- installation: Nyeri Junior School
    (158, 38, 'registration', 8500.00, '2026-08-18', NULL),  -- registration: Thika Road Junior School
    (159, 39, 'registration', 8500.00, '2026-08-19', NULL),  -- registration: Machakos School
    (160, 40, 'registration', 8500.00, '2026-08-20', NULL),  -- registration: Kakamega School
    (161, 41, 'registration', 8500.00, '2026-08-21', NULL),  -- registration: Meru National Polytechnic
    (162, 40, 'installation', 10000.00, '2026-08-25', NULL),  -- installation: Kakamega School
    (163, 36, 'monthly', 2000.00, '2026-08-26', '2026-08'),  -- 2026-08: Precious Blood Riruta
    (164, 37, 'monthly', 1200.00, '2026-08-27', '2026-08'),  -- 2026-08: Nyeri Junior School
    (165, 35, 'monthly', 3150.00, '2026-08-28', '2026-08'),  -- 2026-08: Kilimani Junior School
    (166, 42, 'registration', 8500.00, '2026-09-02', NULL),  -- registration: Kisii National Polytechnic
    (167, 38, 'installation', 10000.00, '2026-09-03', NULL),  -- installation: Thika Road Junior School
    (168, 39, 'installation', 10000.00, '2026-09-04', NULL),  -- installation: Machakos School
    (169, 41, 'installation', 10000.00, '2026-09-08', NULL),  -- installation: Meru National Polytechnic
    (170, 43, 'registration', 8500.00, '2026-09-09', NULL),  -- registration: Bungoma Primary School
    (171, 42, 'installation', 10000.00, '2026-09-10', NULL),  -- installation: Kisii National Polytechnic
    (172, 34, 'monthly', 1380.00, '2026-09-14', '2026-08'),  -- 2026-08 late, bill + fine: Moi Avenue Primary School
    (173, 34, 'reconnection', 1000.00, '2026-09-15', '2026-08'),  -- reconnection (2026-08 bill): Moi Avenue Primary School
    (174, 44, 'registration', 8500.00, '2026-09-16', NULL),  -- registration: Garissa Junior School
    (175, 44, 'installation', 10000.00, '2026-09-21', NULL),  -- installation: Garissa Junior School
    (176, 36, 'monthly', 3600.00, '2026-09-22', '2026-09'),  -- 2026-09: Precious Blood Riruta
    (177, 43, 'installation', 10000.00, '2026-09-24', NULL),  -- installation: Bungoma Primary School
    (178, 37, 'monthly', 1800.00, '2026-09-24', '2026-09'),  -- 2026-09: Nyeri Junior School
    (179, 35, 'monthly', 3500.00, '2026-09-25', '2026-09'),  -- 2026-09: Kilimani Junior School
    (180, 39, 'monthly', 3500.00, '2026-09-26', '2026-09'),  -- 2026-09: Machakos School
    (181, 40, 'monthly', 2000.00, '2026-09-27', '2026-09'),  -- 2026-09: Kakamega School
    (182, 34, 'monthly', 1200.00, '2026-09-28', '2026-09'),  -- 2026-09: Moi Avenue Primary School
    (183, 41, 'monthly', 4000.00, '2026-09-28', '2026-09'),  -- 2026-09: Meru National Polytechnic
    (184, 45, 'registration', 8500.00, '2026-10-07', NULL),  -- registration: Embu Junior School
    (185, 46, 'registration', 8500.00, '2026-10-13', NULL),  -- registration: Nyeri National Polytechnic
    (186, 38, 'monthly', 1380.00, '2026-10-15', '2026-09'),  -- 2026-09 late, bill + fine: Thika Road Junior School
    (187, 38, 'reconnection', 1000.00, '2026-10-16', '2026-09'),  -- reconnection (2026-09 bill): Thika Road Junior School
    (188, 40, 'monthly', 3150.00, '2026-10-20', '2026-10'),  -- 2026-10: Kakamega School
    (189, 45, 'installation', 10000.00, '2026-10-22', NULL),  -- installation: Embu Junior School
    (190, 36, 'monthly', 4000.00, '2026-10-22', '2026-10'),  -- 2026-10: Precious Blood Riruta
    (191, 35, 'monthly', 3500.00, '2026-10-25', '2026-10'),  -- 2026-10: Kilimani Junior School
    (192, 43, 'monthly', 1200.00, '2026-10-25', '2026-10'),  -- 2026-10: Bungoma Primary School
    (193, 46, 'installation', 10000.00, '2026-10-26', NULL),  -- installation: Nyeri National Polytechnic
    (194, 34, 'monthly', 1200.00, '2026-10-26', '2026-10'),  -- 2026-10: Moi Avenue Primary School
    (195, 41, 'monthly', 4000.00, '2026-10-28', '2026-10'),  -- 2026-10: Meru National Polytechnic
    (196, 44, 'monthly', 1200.00, '2026-10-29', '2026-10'),  -- 2026-10: Garissa Junior School
    (197, 38, 'monthly', 1200.00, '2026-10-30', '2026-10'),  -- 2026-10: Thika Road Junior School
    (198, 37, 'monthly', 2300.00, '2026-11-05', '2026-10'),  -- 2026-10 late, bill + fine: Nyeri Junior School
    (199, 47, 'registration', 8500.00, '2026-11-10', NULL),  -- registration: Malindi Junior School
    (200, 47, 'installation', 10000.00, '2026-11-18', NULL),  -- installation: Malindi Junior School
    (201, 42, 'monthly', 4025.00, '2026-11-19', '2026-10'),  -- 2026-10 late, bill + fine: Kisii National Polytechnic
    (202, 48, 'registration', 8500.00, '2026-11-20', NULL),  -- registration: Kitale Primary School
    (203, 46, 'monthly', 3500.00, '2026-11-20', '2026-11'),  -- 2026-11: Nyeri National Polytechnic
    (204, 42, 'reconnection', 1000.00, '2026-11-20', '2026-10'),  -- reconnection (2026-10 bill): Kisii National Polytechnic
    (205, 41, 'monthly', 6300.00, '2026-11-25', '2026-11'),  -- 2026-11: Meru National Polytechnic
    (206, 34, 'monthly', 1200.00, '2026-11-26', '2026-11'),  -- 2026-11: Moi Avenue Primary School
    (207, 37, 'monthly', 2000.00, '2026-11-27', '2026-11'),  -- 2026-11: Nyeri Junior School
    (208, 48, 'installation', 10000.00, '2026-11-28', NULL),  -- installation: Kitale Primary School
    (209, 38, 'monthly', 1200.00, '2026-11-28', '2026-11'),  -- 2026-11: Thika Road Junior School
    (210, 42, 'monthly', 3500.00, '2026-11-28', '2026-11'),  -- 2026-11: Kisii National Polytechnic
    (211, 43, 'monthly', 1800.00, '2026-11-30', '2026-11'),  -- 2026-11: Bungoma Primary School
    (212, 49, 'registration', 8500.00, '2026-12-02', NULL),  -- registration: Voi Primary School
    (213, 1, 'monthly', 7000.00, '2026-12-02', '2026-12'),  -- 2026-12: University of Nairobi
    (214, 21, 'monthly', 4025.00, '2026-12-03', '2026-11'),  -- 2026-11 late, bill + fine: Kenya Utalii College
    (215, 2, 'monthly', 7000.00, '2026-12-03', '2026-12'),  -- 2026-12: Kenyatta University
    (216, 20, 'monthly', 3500.00, '2026-12-03', '2026-12'),  -- 2026-12: Kenya Institute of Highways and Building Technology
    (217, 21, 'reconnection', 1000.00, '2026-12-03', '2026-10'),  -- reconnection (2026-10 bill): Kenya Utalii College
    (218, 3, 'monthly', 7000.00, '2026-12-04', '2026-12'),  -- 2026-12: Jomo Kenyatta University of Agriculture and Technology
    (219, 19, 'monthly', 7000.00, '2026-12-04', '2026-12'),  -- 2026-12: Kenya Medical Training College
    (220, 50, 'registration', 8500.00, '2026-12-05', NULL),  -- registration: Isiolo Girls High School
    (221, 34, 'monthly', 1200.00, '2026-12-05', '2026-12'),  -- 2026-12: Moi Avenue Primary School
    (222, 5, 'monthly', 7000.00, '2026-12-05', '2026-12'),  -- 2026-12: Maseno University
    (223, 24, 'monthly', 3500.00, '2026-12-05', '2026-12'),  -- 2026-12: Kisumu National Polytechnic
    (224, 38, 'monthly', 1200.00, '2026-12-06', '2026-12'),  -- 2026-12: Thika Road Junior School
    (225, 7, 'monthly', 7000.00, '2026-12-06', '2026-12'),  -- 2026-12: University of Eldoret
    (226, 41, 'monthly', 7000.00, '2026-12-07', '2026-12'),  -- 2026-12: Meru National Polytechnic
    (227, 10, 'monthly', 7000.00, '2026-12-07', '2026-12'),  -- 2026-12: Strathmore University
    (228, 51, 'registration', 8500.00, '2026-12-08', NULL),  -- registration: Naivasha Junior School
    (229, 11, 'monthly', 4000.00, '2026-12-08', '2026-12'),  -- 2026-12: Alliance High School
    (230, 12, 'monthly', 3150.00, '2026-12-08', '2026-12'),  -- 2026-12: The Kenya High School
    (231, 50, 'installation', 10000.00, '2026-12-09', NULL),  -- installation: Isiolo Girls High School
    (232, 46, 'monthly', 3500.00, '2026-12-09', '2026-12'),  -- 2026-12: Nyeri National Polytechnic
    (233, 22, 'monthly', 3500.00, '2026-12-09', '2026-12'),  -- 2026-12: Nairobi Technical Training Institute
    (234, 30, 'monthly', 1800.00, '2026-12-09', '2026-12'),  -- 2026-12: Lakeview Primary School
    (235, 26, 'monthly', 3500.00, '2026-12-10', '2026-12');  -- 2026-12: Eldoret National Polytechnic

-- 11. Overdue fines (15 percent of the bill, applied once per month)
INSERT INTO overdue_fines (fine_id, institution_id, billing_month, fine_amount, settled) VALUES
    (1, 4, '2026-09', 1050.00, TRUE),  -- Egerton University, settled
    (2, 16, '2026-09', 300.00, TRUE),  -- Maseno School, settled
    (3, 18, '2026-09', 300.00, FALSE),  -- Nakuru High School, UNPAID
    (4, 29, '2026-09', 180.00, TRUE),  -- Kibera Hill Primary School, settled
    (5, 30, '2026-09', 180.00, TRUE),  -- Lakeview Primary School, settled
    (6, 6, '2026-10', 1050.00, FALSE),  -- Moi University, UNPAID
    (7, 8, '2026-10', 1050.00, TRUE),  -- Pwani University, settled
    (8, 18, '2026-10', 300.00, FALSE),  -- Nakuru High School, UNPAID
    (9, 21, '2026-10', 525.00, TRUE),  -- Kenya Utalii College, settled
    (10, 24, '2026-10', 525.00, TRUE),  -- Kisumu National Polytechnic, settled
    (11, 31, '2026-10', 180.00, TRUE),  -- Mwatate Junior School, settled
    (12, 33, '2026-08', 180.00, FALSE),  -- Olympic Primary School, UNPAID
    (13, 34, '2026-08', 180.00, TRUE),  -- Moi Avenue Primary School, settled
    (14, 33, '2026-09', 180.00, FALSE),  -- Olympic Primary School, UNPAID
    (15, 38, '2026-09', 180.00, TRUE),  -- Thika Road Junior School, settled
    (16, 37, '2026-10', 300.00, TRUE),  -- Nyeri Junior School, settled
    (17, 39, '2026-10', 525.00, FALSE),  -- Machakos School, UNPAID
    (18, 42, '2026-10', 525.00, TRUE),  -- Kisii National Polytechnic, settled
    (19, 6, '2026-11', 1050.00, FALSE),  -- Moi University, UNPAID
    (20, 9, '2026-11', 1050.00, FALSE),  -- Technical University of Kenya, UNPAID
    (21, 21, '2026-11', 525.00, TRUE),  -- Kenya Utalii College, settled
    (22, 27, '2026-11', 525.00, FALSE),  -- Thika Technical Training Institute, UNPAID
    (23, 35, '2026-11', 525.00, FALSE),  -- Kilimani Junior School, UNPAID
    (24, 36, '2026-11', 600.00, FALSE),  -- Precious Blood Riruta, UNPAID
    (25, 39, '2026-11', 525.00, FALSE),  -- Machakos School, UNPAID
    (26, 40, '2026-11', 525.00, FALSE),  -- Kakamega School, UNPAID
    (27, 44, '2026-11', 180.00, FALSE),  -- Garissa Junior School, UNPAID
    (28, 45, '2026-11', 300.00, FALSE);  -- Embu Junior School, UNPAID

-- 12. Disconnections (bill + fine unpaid after the 10th of the next month)
INSERT INTO disconnections (disconnection_id, institution_id, disconnected_on, reconnected, reconnected_on) VALUES
    (1, 4, '2026-10-11', TRUE, '2026-10-14'),  -- Egerton University, reconnected 2026-10-14
    (2, 18, '2026-10-11', FALSE, NULL),  -- Nakuru High School, still disconnected
    (3, 29, '2026-10-11', TRUE, '2026-10-20'),  -- Kibera Hill Primary School, reconnected 2026-10-20
    (4, 6, '2026-11-11', FALSE, NULL),  -- Moi University, still disconnected
    (5, 8, '2026-11-11', TRUE, '2026-11-13'),  -- Pwani University, reconnected 2026-11-13
    (6, 21, '2026-11-11', TRUE, '2026-12-03'),  -- Kenya Utalii College, reconnected 2026-12-03
    (7, 33, '2026-09-11', FALSE, NULL),  -- Olympic Primary School, still disconnected
    (8, 34, '2026-09-11', TRUE, '2026-09-15'),  -- Moi Avenue Primary School, reconnected 2026-09-15
    (9, 38, '2026-10-11', TRUE, '2026-10-16'),  -- Thika Road Junior School, reconnected 2026-10-16
    (10, 39, '2026-11-11', FALSE, NULL),  -- Machakos School, still disconnected
    (11, 42, '2026-11-11', TRUE, '2026-11-20');  -- Kisii National Polytechnic, reconnected 2026-11-20

-- 13. Self-check: the counts below should read
-- bandwidth_plans 5, lan_node_tiers 4, institutions 52, contact_persons 52, readiness_assessments 60, equipment_orders 11, installations 47, subscriptions 45, upgrades 12, payments 235, overdue_fines 28, disconnections 11.
SELECT 'bandwidth_plans' AS table_name, COUNT(*) AS row_count FROM bandwidth_plans
UNION ALL SELECT 'lan_node_tiers', COUNT(*) FROM lan_node_tiers
UNION ALL SELECT 'institutions', COUNT(*) FROM institutions
UNION ALL SELECT 'contact_persons', COUNT(*) FROM contact_persons
UNION ALL SELECT 'readiness_assessments', COUNT(*) FROM readiness_assessments
UNION ALL SELECT 'equipment_orders', COUNT(*) FROM equipment_orders
UNION ALL SELECT 'installations', COUNT(*) FROM installations
UNION ALL SELECT 'subscriptions', COUNT(*) FROM subscriptions
UNION ALL SELECT 'upgrades', COUNT(*) FROM upgrades
UNION ALL SELECT 'payments', COUNT(*) FROM payments
UNION ALL SELECT 'overdue_fines', COUNT(*) FROM overdue_fines
UNION ALL SELECT 'disconnections', COUNT(*) FROM disconnections;
