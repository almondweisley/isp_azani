package dao;

import db.DBConnection;
import model.ReportTable;

import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.ResultSetMetaData;
import java.sql.SQLException;
import java.time.YearMonth;
import java.time.format.DateTimeFormatter;
import java.time.format.DateTimeParseException;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;

// One method per list in task 3 and per computation in task 4.
// Every method returns a ReportTable (headings plus rows), so ReportsForm can show any
// report in one JTable without writing a separate model class per report.
// Headings come from the SQL aliases (AS `...`), read back through ResultSetMetaData.
// Dates pass through DATE_FORMAT, so they reach Java as text; no time zone can shift them.
public class ReportDAO {

    // Must match the CHECK constraint on payments.payment_type.
    private static final String REGISTRATION = "registration";
    private static final String INSTALLATION = "installation";
    private static final String MONTHLY      = "monthly";
    private static final String RECONNECTION = "reconnection";

    // Month filter. The reports that can be narrowed to a month carry one extra ? that is
    // compared with LIKE: "2026-10" matches that month only, and "%" (SQL's wildcard for
    // any text) matches every month. So "All months" and one month run the same query.
    private static final String ALL_MONTHS = "%";

    // "October 2026", for report titles; Locale.ENGLISH keeps the month name English on any PC.
    private static final DateTimeFormatter MONTH_NAME = DateTimeFormatter.ofPattern("MMMM yyyy", Locale.ENGLISH);

    // Shared by 3(d), 4(a) and 4(b): all equipment orders totalled per institution.
    // Declared first: a static field may only use constants declared above it.
    // Totalling BEFORE the join means one row per institution, so nothing is counted twice.
    private static final String EQUIPMENT_TOTALS =
            "(SELECT o.institution_id, "
                    + "        SUM(o.computer_qty) AS pcs, "
                    + "        GROUP_CONCAT(CONCAT(t.min_nodes, '-', t.max_nodes) SEPARATOR ', ') AS tiers, "
                    + "        SUM(o.computer_cost) AS pc_cost, "
                    + "        SUM(o.lan_cost) AS lan_cost, "
                    + "        SUM(o.total_cost) AS total "
                    + " FROM equipment_orders o "
                    + " LEFT JOIN lan_node_tiers t ON t.tier_id = o.tier_id "
                    + " GROUP BY o.institution_id) ";

    // ---------------------------------------------------------------- task 3

    // Brief 3(a): every institution with its contact person.
    // LEFT JOIN keeps an institution even when its contact row is missing.
    // EXISTS marks whether the registration fee is on record.
    private static final String REGISTERED_INSTITUTIONS =
            "SELECT i.institution_id AS `ID`, i.name AS `Institution`, i.type AS `Category`, "
                    + "       i.address AS `Address`, "
                    + "       DATE_FORMAT(i.registered_on, '%Y-%m-%d') AS `Registered on`, "
                    + "       i.status AS `Status`, c.full_name AS `Contact person`, "
                    + "       c.phone AS `Phone`, c.email AS `Email`, "
                    + "       CASE WHEN EXISTS (SELECT 1 FROM payments p "
                    + "                         WHERE p.institution_id = i.institution_id "
                    + "                           AND p.payment_type = 'registration') "
                    + "            THEN 'Yes' ELSE 'No' END AS `Fee paid` "
                    + "FROM institutions i "
                    + "LEFT JOIN contact_persons c ON c.institution_id = i.institution_id "
                    + "ORDER BY i.name";

    // Brief 3(b): a defaulter holds at least one unsettled overdue fine.
    // By month: only fines on that month's bill (billing_month is already text, "2026-10").
    private static final String DEFAULTERS =
            "SELECT i.institution_id AS `ID`, i.name AS `Institution`, i.type AS `Category`, "
                    + "       COUNT(*) AS `Months fined`, "
                    + "       GROUP_CONCAT(f.billing_month ORDER BY f.billing_month SEPARATOR ', ') AS `Months`, "
                    + "       SUM(f.fine_amount) AS `Fines owed`, "
                    + "       CASE WHEN EXISTS (SELECT 1 FROM disconnections d "
                    + "                         WHERE d.institution_id = i.institution_id "
                    + "                           AND d.reconnected = FALSE) "
                    + "            THEN 'Disconnected' ELSE 'Connected' END AS `Service` "
                    + "FROM institutions i "
                    + "JOIN overdue_fines f ON f.institution_id = i.institution_id "
                    + "WHERE f.settled = FALSE AND f.billing_month LIKE ? "
                    + "GROUP BY i.institution_id, i.name, i.type "
                    + "ORDER BY i.name";

    // Brief 3(c): every disconnection on record, open ones first.
    // By month: disconnections made in that month.
    private static final String DISCONNECTION_ISSUES =
            "SELECT i.institution_id AS `ID`, i.name AS `Institution`, i.type AS `Category`, "
                    + "       c.phone AS `Contact phone`, "
                    + "       DATE_FORMAT(d.disconnected_on, '%Y-%m-%d') AS `Disconnected on`, "
                    + "       CASE WHEN d.reconnected THEN 'Reconnected' ELSE 'Still disconnected' END AS `State`, "
                    + "       DATE_FORMAT(d.reconnected_on, '%Y-%m-%d') AS `Reconnected on` "
                    + "FROM disconnections d "
                    + "JOIN institutions i ON i.institution_id = d.institution_id "
                    + "LEFT JOIN contact_persons c ON c.institution_id = i.institution_id "
                    + "WHERE DATE_FORMAT(d.disconnected_on, '%Y-%m') LIKE ? "
                    + "ORDER BY d.reconnected, d.disconnected_on, i.name";

    // Brief 3(d): the latest site visit plus everything bought, one row per institution.
    private static final String INFRASTRUCTURE =
            "SELECT i.institution_id AS `ID`, i.name AS `Institution`, "
                    + "       DATE_FORMAT(ra.visit_date, '%Y-%m-%d') AS `Visit date`, "
                    + "       ra.user_count AS `Users`, "
                    + "       CASE ra.has_computers WHEN 1 THEN 'Yes' WHEN 0 THEN 'No' END AS `Has PCs`, "
                    + "       CASE ra.has_lan WHEN 1 THEN 'Yes' WHEN 0 THEN 'No' END AS `Has LAN`, "
                    + "       CASE ra.is_ready WHEN 1 THEN 'Ready' WHEN 0 THEN 'Not ready' "
                    + "            ELSE 'Not visited' END AS `Readiness`, "
                    + "       COALESCE(e.pcs, 0) AS `PCs bought`, "
                    + "       COALESCE(e.tiers, 'None') AS `LAN tier`, "
                    + "       COALESCE(e.pc_cost, 0.00) AS `PC cost`, "
                    + "       COALESCE(e.lan_cost, 0.00) AS `LAN cost`, "
                    + "       COALESCE(e.total, 0.00) AS `Equipment total` "
                    + "FROM institutions i "
                    + "LEFT JOIN readiness_assessments ra "
                    + "       ON ra.assessment_id = (SELECT r2.assessment_id FROM readiness_assessments r2 "
                    + "                              WHERE r2.institution_id = i.institution_id "
                    + "                              ORDER BY r2.visit_date DESC, r2.assessment_id DESC "
                    + "                              LIMIT 1) "
                    + "LEFT JOIN " + EQUIPMENT_TOTALS + "e ON e.institution_id = i.institution_id "
                    + "ORDER BY i.name";

    // ---------------------------------------------------------------- task 4

    // Brief 4(a): registration fee + installation fee + PCs + LAN.
    // Fees come from payments (money recorded), equipment from equipment_orders.
    // Each side is totalled in its own derived table first, so joining both
    // cannot multiply rows (two payments x three orders would give six rows).
    // The two ? marks take REGISTRATION and INSTALLATION, in that order.
    private static final String INSTALLATION_COST =
            "SELECT i.institution_id AS `ID`, i.name AS `Institution`, i.type AS `Category`, "
                    + "       COALESCE(p.reg, 0.00) AS `Registration`, "
                    + "       COALESCE(p.inst, 0.00) AS `Installation`, "
                    + "       COALESCE(e.pc_cost, 0.00) AS `PCs`, "
                    + "       COALESCE(e.lan_cost, 0.00) AS `LAN`, "
                    + "       COALESCE(p.reg, 0.00) + COALESCE(p.inst, 0.00) "
                    + "     + COALESCE(e.pc_cost, 0.00) + COALESCE(e.lan_cost, 0.00) AS `Total installation cost` "
                    + "FROM institutions i "
                    + "LEFT JOIN (SELECT institution_id, "
                    + "                  SUM(CASE WHEN payment_type = ? THEN amount ELSE 0.00 END) AS reg, "
                    + "                  SUM(CASE WHEN payment_type = ? THEN amount ELSE 0.00 END) AS inst "
                    + "           FROM payments GROUP BY institution_id) p "
                    + "       ON p.institution_id = i.institution_id "
                    + "LEFT JOIN " + EQUIPMENT_TOTALS + "e ON e.institution_id = i.institution_id "
                    + "ORDER BY i.name";

    // Brief 4(b): every institution that bought any equipment.
    // A plain JOIN (not LEFT) drops institutions with no order, which is the point here.
    private static final String EQUIPMENT_COST =
            "SELECT i.institution_id AS `ID`, i.name AS `Institution`, i.type AS `Category`, "
                    + "       CASE WHEN e.pcs > 0 AND e.lan_cost > 0 THEN 'PCs and LAN' "
                    + "            WHEN e.pcs > 0 THEN 'PCs only' "
                    + "            ELSE 'LAN only' END AS `Bought`, "
                    + "       e.pcs AS `PCs`, e.pc_cost AS `PC cost`, "
                    + "       COALESCE(e.tiers, 'None') AS `LAN tier`, e.lan_cost AS `LAN cost`, "
                    + "       e.total AS `Total` "
                    + "FROM " + EQUIPMENT_TOTALS + "e "
                    + "JOIN institutions i ON i.institution_id = e.institution_id "
                    + "ORDER BY i.name";

    // Brief 4(c): one row per upgrade, using the rate stored on the upgrade row.
    // The discount applies in the upgrade month only; later months pay full price.
    // bandwidth_plans is joined twice under two aliases: bo (old plan) and bn (new plan).
    // By month: upgrades made in that month.
    private static final String UPGRADED_CHARGES =
            "SELECT i.institution_id AS `ID`, i.name AS `Institution`, i.type AS `Category`, "
                    + "       DATE_FORMAT(u.upgraded_on, '%Y-%m-%d') AS `Upgraded on`, "
                    + "       CONCAT(bo.mbps, ' to ', bn.mbps, ' Mbps') AS `Upgrade`, "
                    + "       CONCAT(ROUND(u.discount_rate * 100), '%') AS `Discount`, "
                    + "       ROUND(bn.monthly_cost * u.discount_rate, 2) AS `Discount amount`, "
                    + "       ROUND(bn.monthly_cost * (1 - u.discount_rate), 2) AS `Upgrade-month charge`, "
                    + "       bn.monthly_cost AS `Monthly charge after` "
                    + "FROM upgrades u "
                    + "JOIN subscriptions s ON s.subscription_id = u.subscription_id "
                    + "JOIN institutions i ON i.institution_id = s.institution_id "
                    + "JOIN bandwidth_plans bo ON bo.plan_id = u.old_plan_id "
                    + "JOIN bandwidth_plans bn ON bn.plan_id = u.new_plan_id "
                    + "WHERE DATE_FORMAT(u.upgraded_on, '%Y-%m') LIKE ? "
                    + "ORDER BY i.name, u.upgraded_on";

    // Brief 4(d): money collected per institution category.
    // A late month is one monthly payment holding bill + fine (8050 = 7000 + 1050),
    // so the bill part is monthly payments minus the fines settled with them.
    // Unsettled fines are not collected money; they belong to 3(b) instead.
    // Payments and fines are totalled per institution first (no fan-out), then grouped by type.
    // FIELD() returns the position of type in its list, giving school order, not A to Z.
    // By month: money paid in that month. A settled fine counts in the month it was paid,
    // found by joining it to the late monthly payment that carried it (same bill month).
    // The ? marks take MONTHLY, RECONNECTION and the month, then MONTHLY and the month again.
    private static final String CHARGES_BY_CATEGORY =
            "SELECT i.type AS `Category`, "
                    + "       COUNT(*) AS `Institutions`, "
                    + "       SUM(COALESCE(p.monthly, 0.00)) - SUM(COALESCE(f.fines, 0.00)) AS `Monthly charges`, "
                    + "       SUM(COALESCE(f.fines, 0.00)) AS `Overdue fines`, "
                    + "       SUM(COALESCE(p.reconnection, 0.00)) AS `Reconnection fees`, "
                    + "       SUM(COALESCE(p.monthly, 0.00)) + SUM(COALESCE(p.reconnection, 0.00)) AS `Total collected` "
                    + "FROM institutions i "
                    + "LEFT JOIN (SELECT institution_id, "
                    + "                  SUM(CASE WHEN payment_type = ? THEN amount ELSE 0.00 END) AS monthly, "
                    + "                  SUM(CASE WHEN payment_type = ? THEN amount ELSE 0.00 END) AS reconnection "
                    + "           FROM payments WHERE DATE_FORMAT(paid_on, '%Y-%m') LIKE ? "
                    + "           GROUP BY institution_id) p "
                    + "       ON p.institution_id = i.institution_id "
                    + "LEFT JOIN (SELECT f.institution_id, SUM(f.fine_amount) AS fines "
                    + "           FROM overdue_fines f "
                    + "           JOIN payments pf ON pf.institution_id = f.institution_id "
                    + "                           AND pf.payment_type = ? "
                    + "                           AND pf.billing_month = f.billing_month "
                    + "           WHERE f.settled = TRUE AND DATE_FORMAT(pf.paid_on, '%Y-%m') LIKE ? "
                    + "           GROUP BY f.institution_id) f "
                    + "       ON f.institution_id = i.institution_id "
                    + "GROUP BY i.type "
                    + "ORDER BY FIELD(i.type, 'primary', 'junior', 'senior', 'college')";

    // Brief 4(e): one row per institution, one column per service (a pivot).
    // Each SUM(CASE ...) keeps only one payment type; the ? marks take the four types in order,
    // then the month. Monthly includes any fine paid with a late bill.
    // By month: payments made in that month. The month test sits in the ON clause, not in a
    // WHERE, so an institution that paid nothing that month still gets its row, with zeros.
    private static final String AMOUNT_PER_SERVICE =
            "SELECT i.institution_id AS `ID`, i.name AS `Institution`, i.type AS `Category`, "
                    + "       SUM(CASE WHEN p.payment_type = ? THEN p.amount ELSE 0.00 END) AS `Registration`, "
                    + "       SUM(CASE WHEN p.payment_type = ? THEN p.amount ELSE 0.00 END) AS `Installation`, "
                    + "       SUM(CASE WHEN p.payment_type = ? THEN p.amount ELSE 0.00 END) AS `Monthly`, "
                    + "       SUM(CASE WHEN p.payment_type = ? THEN p.amount ELSE 0.00 END) AS `Reconnection`, "
                    + "       COALESCE(SUM(p.amount), 0.00) AS `Total` "
                    + "FROM institutions i "
                    + "LEFT JOIN payments p ON p.institution_id = i.institution_id "
                    + "                    AND DATE_FORMAT(p.paid_on, '%Y-%m') LIKE ? "
                    + "GROUP BY i.institution_id, i.name, i.type "
                    + "ORDER BY i.name";

    // ---------------------------------------------------------------- public methods

    public ReportTable registeredInstitutions() throws SQLException {
        return run("3(a) Registered institutions", REGISTERED_INSTITUTIONS);
    }

    // The five reports below that take a YearMonth can be narrowed to one month; null means all months.

    public ReportTable defaulters(YearMonth month) throws SQLException {
        return run(titled("3(b) Defaulters", "bills of", month), DEFAULTERS, pattern(month));
    }

    public ReportTable disconnectionIssues(YearMonth month) throws SQLException {
        return run(titled("3(c) Institutions with disconnection issues", "disconnected in", month),
                DISCONNECTION_ISSUES, pattern(month));
    }

    public ReportTable infrastructureRequirements() throws SQLException {
        return run("3(d) Infrastructure requirements per institution", INFRASTRUCTURE);
    }

    public ReportTable installationCost() throws SQLException {
        return run("4(a) Total installation cost per institution", INSTALLATION_COST,
                REGISTRATION, INSTALLATION)
                .withTotalRow("TOTAL", 1);                 // label goes in the Institution column
    }

    public ReportTable equipmentCost() throws SQLException {
        return run("4(b) PC and LAN cost per institution", EQUIPMENT_COST)
                .withTotalRow("TOTAL", 1);
    }

    public ReportTable upgradedCharges(YearMonth month) throws SQLException {
        return run(titled("4(c) Monthly charges for upgraded services", "upgraded in", month),
                UPGRADED_CHARGES, pattern(month))
                .withTotalRow("TOTAL", 1);
    }

    public ReportTable chargesByCategory(YearMonth month) throws SQLException {
        return run(titled("4(d) Monthly charges, fines and reconnection fees by category", "paid in", month),
                CHARGES_BY_CATEGORY, MONTHLY, RECONNECTION, pattern(month), MONTHLY, pattern(month))
                .withTotalRow("TOTAL", 0);                 // label goes in the Category column
    }

    public ReportTable amountPerService(YearMonth month) throws SQLException {
        return run(titled("4(e) Amount per service by institution", "paid in", month), AMOUNT_PER_SERVICE,
                REGISTRATION, INSTALLATION, MONTHLY, RECONNECTION, pattern(month))
                .withTotalRow("TOTAL", 1);
    }

    // Every month that has something a report can be narrowed to: payments, fines,
    // disconnections or upgrades. UNION (not UNION ALL) drops the repeats. Newest first.
    private static final String MONTHS =
            "SELECT DATE_FORMAT(paid_on, '%Y-%m') AS m FROM payments "
                    + "UNION SELECT billing_month FROM overdue_fines "
                    + "UNION SELECT DATE_FORMAT(disconnected_on, '%Y-%m') FROM disconnections "
                    + "UNION SELECT DATE_FORMAT(upgraded_on, '%Y-%m') FROM upgrades "
                    + "ORDER BY m DESC";

    public List<YearMonth> listMonths() throws SQLException {
        List<YearMonth> months = new ArrayList<>();
        try (Connection conn = DBConnection.getConnection();
             PreparedStatement ps = conn.prepareStatement(MONTHS);
             ResultSet rs = ps.executeQuery()) {
            while (rs.next()) {
                String text = rs.getString(1);
                if (text == null) {
                    continue;
                }
                try {
                    months.add(YearMonth.parse(text));              // "2026-10" becomes a YearMonth
                } catch (DateTimeParseException badRow) {
                    // a malformed billing month is skipped rather than breaking the whole list
                }
            }
        }
        return months;
    }

    // "2026-10" for one month, "%" for all months (see ALL_MONTHS).
    private static String pattern(YearMonth month) {
        return month == null ? ALL_MONTHS : month.toString();
    }

    // Adds the month to a report's title, so the screen, the printout and the CSV all say
    // which month they cover: "3(b) Defaulters, bills of October 2026".
    private static String titled(String title, String meaning, YearMonth month) {
        return month == null ? title : title + ", " + meaning + " " + month.format(MONTH_NAME);
    }

    // One runner for every report. Object... params is varargs: zero or more values,
    // bound to the ? marks in the order they appear in the SQL text.
    private ReportTable run(String title, String sql, Object... params) throws SQLException {
        try (Connection conn = DBConnection.getConnection();
             PreparedStatement ps = conn.prepareStatement(sql)) {
            for (int k = 0; k < params.length; k++) {
                ps.setObject(k + 1, params[k]);              // JDBC counts parameters from 1
            }
            try (ResultSet rs = ps.executeQuery()) {
                ResultSetMetaData md = rs.getMetaData();     // describes the columns, not the rows
                int n = md.getColumnCount();
                List<String> columns = new ArrayList<>();
                for (int c = 1; c <= n; c++) {
                    columns.add(md.getColumnLabel(c));       // the alias; getColumnName gives the raw name
                }
                List<Object[]> rows = new ArrayList<>();
                while (rs.next()) {
                    Object[] row = new Object[n];
                    for (int c = 1; c <= n; c++) {
                        row[c - 1] = rs.getObject(c);        // DECIMAL arrives as BigDecimal, NULL as null
                    }
                    rows.add(row);
                }
                return new ReportTable(title, columns, rows);
            }
        }
    }
}