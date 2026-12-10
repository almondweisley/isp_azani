package model;

import java.math.BigDecimal;
import java.time.LocalDate;
import java.time.YearMonth;

public class ReconnectionPayment extends Payment {

    private final YearMonth causeMonth;   // the bill month whose non-payment caused the disconnection

    public ReconnectionPayment(int institutionId, LocalDate paidOn, YearMonth causeMonth) {
        super(institutionId, paidOn);
        this.causeMonth = causeMonth;
    }

    // The payments row records which bill led to the cut, like the sample data does.
    @Override
    public String getBillingMonth() {
        return causeMonth == null ? null : causeMonth.toString();
    }

    @Override
    public String getType() {
        return "reconnection";
    }

    @Override
    public BigDecimal amountDue() {
        return money(Fees.RECONNECTION);
    }
}
