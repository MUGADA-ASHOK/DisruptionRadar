@IsTest
public class DrTestData {

    public static Account supplier(String name, Decimal reliability, String status) {
        Account a = new Account(Name = name, Account_Role__c = 'Supplier',
            Supplier_Status__c = status, Reliability_Score__c = reliability);
        insert a;
        return a;
    }

    public static Supplier_Site__c site(Account supplier, String name, Decimal lat, Decimal lon, String status) {
        Supplier_Site__c s = new Supplier_Site__c(Name = name, Supplier__c = supplier.Id,
            Latitude__c = lat, Longitude__c = lon, City__c = name, Country__c = 'Testland', Status__c = status);
        insert s;
        return s;
    }

    public static List<Supplier_Site__c> sites(Account supplier, Integer count, Decimal lat, Decimal lon) {
        List<Supplier_Site__c> rows = new List<Supplier_Site__c>();
        for (Integer i = 0; i < count; i++) {
            rows.add(new Supplier_Site__c(Name = 'Bulk site ' + i, Supplier__c = supplier.Id,
                Latitude__c = lat, Longitude__c = lon, Status__c = 'Active'));
        }
        insert rows;
        return rows;
    }

    public static Component__c component(String name, String requiredCert) {
        Component__c c = new Component__c(Name = name, Required_Certification__c = requiredCert, Standard_Cost__c = 1);
        insert c;
        return c;
    }

    public static Supplier_Component__c supplierComponent(Supplier_Site__c site, Component__c comp,
            Decimal available, Decimal unitCost, Integer leadDays) {
        Supplier_Component__c sc = new Supplier_Component__c(Supplier_Site__c = site.Id, Component__c = comp.Id,
            Monthly_Capacity__c = available, Available_Capacity__c = available,
            Unit_Cost__c = unitCost, Lead_Time_Days__c = leadDays);
        insert sc;
        return sc;
    }

    public static Supplier_Certification__c certificate(Account supplier, String certName, Integer expiryOffsetDays) {
        Supplier_Certification__c c = new Supplier_Certification__c(Supplier__c = supplier.Id,
            Certification_Name__c = certName, Valid_From__c = Date.today().addDays(-730),
            Expiry_Date__c = Date.today().addDays(expiryOffsetDays));
        insert c;
        return c;
    }

    public static Inventory_Balance__c inventory(Component__c comp, Decimal available, Decimal reserved) {
        Inventory_Balance__c i = new Inventory_Balance__c(Component__c = comp.Id, Location__c = 'Test DC',
            Available_Qty__c = available, Reserved_Qty__c = reserved);
        insert i;
        return i;
    }

    /** Creates a purchase order and one line. Status is Open, Shipped, Received or Cancelled. */
    public static Purchase_Order_Line__c incoming(Supplier_Site__c site, Component__c comp, Decimal qty,
            Decimal allocated, Integer daysAhead, String status) {
        Purchase_Order__c po = new Purchase_Order__c(Name = 'PO-T' + String.valueOf(Math.random()).left(8),
            Supplier_Site__c = site.Id, Status__c = status,
            Expected_Delivery_Date__c = Date.today().addDays(daysAhead));
        insert po;
        Purchase_Order_Line__c line = new Purchase_Order_Line__c(Purchase_Order__c = po.Id, Component__c = comp.Id,
            Quantity__c = qty, Allocated_Qty__c = allocated, Unit_Cost__c = 1);
        insert line;
        return line;
    }

    public static Customer_Order__c order(String name, Integer daysAhead, Decimal value) {
        Customer_Order__c o = new Customer_Order__c(Name = name, Customer_Name__c = 'Test Customer',
            Status__c = 'Open', Required_Date__c = Date.today().addDays(daysAhead), Order_Value__c = value);
        insert o;
        return o;
    }

    public static Customer_Order_Line__c orderLine(Customer_Order__c o, Component__c c, Decimal qty) {
        Customer_Order_Line__c l = new Customer_Order_Line__c(Customer_Order__c = o.Id, Component__c = c.Id, Required_Qty__c = qty);
        insert l;
        return l;
    }

    public static Disruption_Event__c disruption(Decimal lat, Decimal lon, String severity) {
        Disruption_Event__c ev = new Disruption_Event__c(Name = 'Test disruption', Event_Type__c = 'Earthquake',
            Severity__c = severity, Latitude__c = lat, Longitude__c = lon,
            Event_Time__c = Datetime.now().addHours(-1), Source__c = 'Manual', Status__c = 'New',
            External_Id__c = 'TEST:' + String.valueOf(Math.random()));
        insert ev;
        return ev;
    }

    public static Exposure_Record__c exposure(Disruption_Event__c ev, Supplier_Site__c site, String status) {
        Exposure_Record__c r = new Exposure_Record__c(Disruption_Event__c = ev.Id, Supplier_Site__c = site.Id,
            Distance_Km__c = 0, Radius_Km_Used__c = 0, Exposure_Status__c = status,
            Unique_Key__c = String.valueOf(ev.Id) + '|' + String.valueOf(site.Id), Calculated_At__c = Datetime.now());
        insert r;
        return r;
    }
        /** Exposed site, a part short by (orderQty minus 1200), one eligible alternative, impact already calculated. */
    public static Disruption_Event__c proposalScenario(Decimal orderQty) {
        Account exposedSupplier = supplier('Exposed supplier', 90, 'Active');
        Supplier_Site__c exposedSite = site(exposedSupplier, 'Exposed site', 24.8, 120.9, 'Active');
        Component__c part = component('Part P', 'None');
        supplierComponent(exposedSite, part, 5000, 4, 14);
        Disruption_Event__c ev = disruption(24.8, 120.9, 'High');
        exposure(ev, exposedSite, 'Potential Exposure');
        inventory(part, 1200, 0);
        orderLine(order('CO-PR', 12, 100000), part, orderQty);
        Account altSupplier = supplier('Alt supplier', 90, 'Active');
        Supplier_Site__c altSite = site(altSupplier, 'Alt site', 35, 136, 'Active');
        supplierComponent(altSite, part, 3000, 5, 10);
        ImpactService.analyze(ev.Id, false);
        return ev;
    }
}