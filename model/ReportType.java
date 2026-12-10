package model;

// The nine reports the brief asks for, as a fixed set of named constants.
// An enum suits this: the list never changes while the program runs, and the
// compiler rejects any report name that is not on it.
public enum ReportType {

    // The third value says whether the report can be narrowed to one month.
    // Registers and one-off costs cannot, so the Reports screen greys out its month box for them.
    REGISTERED_INSTITUTIONS("3(a) Registered institutions", "3a_registered_institutions", false),
    DEFAULTERS("3(b) Defaulters", "3b_defaulters", true),
    DISCONNECTION_ISSUES("3(c) Disconnection issues", "3c_disconnection_issues", true),
    INFRASTRUCTURE("3(d) Infrastructure requirements", "3d_infrastructure", false),
    INSTALLATION_COST("4(a) Total installation cost", "4a_installation_cost", false),
    EQUIPMENT_COST("4(b) PC and LAN cost", "4b_pc_and_lan_cost", false),
    UPGRADED_CHARGES("4(c) Upgraded service charges", "4c_upgraded_charges", true),
    CHARGES_BY_CATEGORY("4(d) Charges, fines, reconnections by category", "4d_charges_by_category", true),
    AMOUNT_PER_SERVICE("4(e) Amount per service by institution", "4e_amount_per_service", true);

    // Each constant carries its own data, set by the constructor above.
    private final String label;
    private final String fileName;
    private final boolean byMonth;

    // An enum constructor is always private: only the constants above can call it.
    ReportType(String label, String fileName, boolean byMonth) {
        this.label = label;
        this.fileName = fileName;
        this.byMonth = byMonth;
    }

    public String getFileName() {
        return fileName;
    }

    public boolean isByMonth() {
        return byMonth;
    }

    // JComboBox shows toString(), so the drop-down lists the brief's wording.
    @Override
    public String toString() {
        return label;
    }
}