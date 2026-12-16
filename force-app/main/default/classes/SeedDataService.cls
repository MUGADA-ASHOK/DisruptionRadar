/**
 * Idempotent demo data loader. Every record carries an External_Id__c, so
 * re-running updates in place instead of creating duplicates.
 * Dates are relative to today so the data never goes stale.
 */
public with sharing class SeedDataService {

    public static void run() {
        upsertSuppliers();
        upsertComponents();
        upsertSites();
        upsertSupplierComponents();
        upsertCertifications();
        upsertInventory();
        upsertPurchaseOrders();
        upsertCustomerOrders();
    }

    // ---------- Suppliers ----------
    private static void upsertSuppliers() {
        List<Account> rows = new List<Account>{
            newSupplier('SUP-001', 'Pacific Microchips Ltd', 92, 'Active'),
            newSupplier('SUP-002', 'Nordic Sensors AB', 88, 'Active'),
            newSupplier('SUP-003', 'Tokyo Precision Parts', 95, 'Active'),
            newSupplier('SUP-004', 'Bharat Electronic Components', 80, 'Active'),
            newSupplier('SUP-005', 'Lone Star Components', 75, 'Active'),
            newSupplier('SUP-006', 'Baja Micro Manufacturing', 70, 'Active'),
            newSupplier('SUP-007', 'Legacy Parts GmbH', 60, 'Inactive')
        };
        Database.upsert(rows, Account.External_Id__c, true);
    }

    private static Account newSupplier(String extId, String name, Decimal reliability, String status) {
        return new Account(External_Id__c = extId, Name = name, Account_Role__c = 'Supplier',
            Supplier_Status__c = status, Reliability_Score__c = reliability);
    }

    // ---------- Components ----------
    private static void upsertComponents() {
        List<Component__c> rows = new List<Component__c>{
            newComponent('C-100', 'C-100 MCU Controller Chip', 'ISO 9001', 4.40),
            newComponent('C-200', 'C-200 Pressure Sensor', 'IATF 16949', 11.80),
            newComponent('C-300', 'C-300 Lithium Battery Cell', 'ISO 9001', 6.90),
            newComponent('C-400', 'C-400 Aluminium Housing', 'None', 2.20),
            newComponent('C-500', 'C-500 Wiring Harness', 'IATF 16949', 19.00)
        };
        Database.upsert(rows, Component__c.External_Id__c, true);
    }

    private static Component__c newComponent(String extId, String name, String cert, Decimal cost) {
        return new Component__c(External_Id__c = extId, Name = name,
            Required_Certification__c = cert, Standard_Cost__c = cost);
    }

    // ---------- Supplier sites (Pacific has two) ----------
    private static void upsertSites() {
        List<Supplier_Site__c> rows = new List<Supplier_Site__c>{
            newSite('SITE-001A', 'SUP-001', 'Pacific Hsinchu Fab', 24.8138, 120.9675, 'Hsinchu', 'Taiwan', 'Active'),
            newSite('SITE-001B', 'SUP-001', 'Pacific Kaohsiung Plant', 22.6273, 120.3014, 'Kaohsiung', 'Taiwan', 'Active'),
            newSite('SITE-002A', 'SUP-002', 'Nordic Gothenburg Works', 57.7089, 11.9746, 'Gothenburg', 'Sweden', 'Active'),
            newSite('SITE-003A', 'SUP-003', 'Tokyo Precision Nagoya', 35.1815, 136.9066, 'Nagoya', 'Japan', 'Active'),
            newSite('SITE-004A', 'SUP-004', 'Bharat Chennai Unit', 13.0827, 80.2707, 'Chennai', 'India', 'Active'),
            newSite('SITE-005A', 'SUP-005', 'Lone Star Austin Plant', 30.2672, -97.7431, 'Austin', 'USA', 'Active'),
            newSite('SITE-006A', 'SUP-006', 'Baja Tijuana Plant', 32.5149, -117.0382, 'Tijuana', 'Mexico', 'Active'),
            newSite('SITE-007A', 'SUP-007', 'Legacy Stuttgart Works', 48.7758, 9.1829, 'Stuttgart', 'Germany', 'Inactive')
        };
        Database.upsert(rows, Supplier_Site__c.External_Id__c, true);
    }

    private static Supplier_Site__c newSite(String extId, String supplierExt, String name,
            Decimal lat, Decimal lon, String city, String country, String status) {
        return new Supplier_Site__c(External_Id__c = extId, Name = name,
            Supplier__r = new Account(External_Id__c = supplierExt),
            Latitude__c = lat, Longitude__c = lon, City__c = city, Country__c = country, Status__c = status);
    }

    // ---------- Supplier components (what each site can make) ----------
    private static void upsertSupplierComponents() {
        List<Supplier_Component__c> rows = new List<Supplier_Component__c>{
            newSC('SC-01', 'SITE-001A', 'C-100', 5000, 4000, 4.20, 14, true),
            newSC('SC-02', 'SITE-001B', 'C-100', 3000, 2500, 4.50, 16, false),
            newSC('SC-03', 'SITE-001B', 'C-300', 20000, 15000, 6.80, 20, true),
            newSC('SC-04', 'SITE-003A', 'C-100', 4000, 3500, 5.10, 10, false),
            newSC('SC-05', 'SITE-003A', 'C-200', 2000, 1800, 12.00, 12, false),
            newSC('SC-06', 'SITE-002A', 'C-200', 3000, 2600, 11.40, 18, true),
            newSC('SC-07', 'SITE-002A', 'C-100', 2500, 2000, 4.80, 21, false),
            newSC('SC-08', 'SITE-004A', 'C-100', 2000, 1500, 3.90, 25, false),
            newSC('SC-09', 'SITE-004A', 'C-400', 10000, 9000, 2.10, 15, true),
            newSC('SC-10', 'SITE-004A', 'C-500', 1500, 1200, 18.50, 22, true),
            newSC('SC-11', 'SITE-005A', 'C-100', 6000, 5500, 3.70, 7, false),  // supplier cert expired
            newSC('SC-12', 'SITE-006A', 'C-100', 300, 200, 3.50, 6, false),    // very low capacity
            newSC('SC-13', 'SITE-007A', 'C-100', 3000, 3000, 3.00, 5, false)  // inactive supplier
        };
        Database.upsert(rows, Supplier_Component__c.External_Id__c, true);
    }

    private static Supplier_Component__c newSC(String extId, String siteExt, String compExt,
            Decimal monthly, Decimal available, Decimal cost, Integer lead, Boolean isPrimary) {
        return new Supplier_Component__c(External_Id__c = extId,
            Supplier_Site__r = new Supplier_Site__c(External_Id__c = siteExt),
            Component__r = new Component__c(External_Id__c = compExt),
            Monthly_Capacity__c = monthly, Available_Capacity__c = available,
            Unit_Cost__c = cost, Lead_Time_Days__c = lead, Is_Primary__c = isPrimary);
    }

    // ---------- Certifications (Lone Star's is already expired) ----------
    private static void upsertCertifications() {
        List<Supplier_Certification__c> rows = new List<Supplier_Certification__c>{
            newCert('CERT-01', 'SUP-001', 'ISO 9001', 365),
            newCert('CERT-02', 'SUP-002', 'ISO 9001', 365),
            newCert('CERT-03', 'SUP-002', 'IATF 16949', 365),
            newCert('CERT-04', 'SUP-003', 'ISO 9001', 400),
            newCert('CERT-05', 'SUP-003', 'IATF 16949', 400),
            newCert('CERT-06', 'SUP-004', 'ISO 9001', 300),
            newCert('CERT-07', 'SUP-004', 'IATF 16949', 300),
            newCert('CERT-08', 'SUP-005', 'ISO 9001', -120),
            newCert('CERT-09', 'SUP-006', 'ISO 9001', 200),
            newCert('CERT-10', 'SUP-007', 'ISO 9001', 200)
        };
        Database.upsert(rows, Supplier_Certification__c.External_Id__c, true);
    }

    private static Supplier_Certification__c newCert(String extId, String supplierExt, String certName, Integer expiryOffsetDays) {
        return new Supplier_Certification__c(External_Id__c = extId,
            Supplier__r = new Account(External_Id__c = supplierExt),
            Certification_Name__c = certName,
            Valid_From__c = Date.today().addDays(-730),
            Expiry_Date__c = Date.today().addDays(expiryOffsetDays));
    }

    // ---------- Inventory ----------
    private static void upsertInventory() {
        List<Inventory_Balance__c> rows = new List<Inventory_Balance__c>{
            newInv('INV-01', 'C-100', 'Plant-A', 1500, 600),
            newInv('INV-02', 'C-100', 'Plant-B', 500, 200),
            newInv('INV-03', 'C-200', 'Plant-A', 5000, 500),
            newInv('INV-04', 'C-300', 'Plant-A', 300, 100),
            newInv('INV-05', 'C-400', 'Plant-A', 4000, 3000),
            newInv('INV-06', 'C-500', 'Plant-A', 100, 0)
        };
        Database.upsert(rows, Inventory_Balance__c.External_Id__c, true);
    }

    private static Inventory_Balance__c newInv(String extId, String compExt, String loc, Decimal avail, Decimal reserved) {
        return new Inventory_Balance__c(External_Id__c = extId,
            Component__r = new Component__c(External_Id__c = compExt),
            Location__c = loc, Available_Qty__c = avail, Reserved_Qty__c = reserved);
    }

    // ---------- Purchase orders and lines (incoming supply) ----------
    private static void upsertPurchaseOrders() {
        List<Purchase_Order__c> pos = new List<Purchase_Order__c>{
            newPO('PO-1001', 'SITE-001A', 'Open', 10),
            newPO('PO-1002', 'SITE-001B', 'Open', 40),     // arrives after most required dates
            newPO('PO-1003', 'SITE-002A', 'Open', 20),
            newPO('PO-1004', 'SITE-004A', 'Open', 15),
            newPO('PO-1005', 'SITE-003A', 'Shipped', 5),   // fully allocated elsewhere
            newPO('PO-1006', 'SITE-001A', 'Received', -30) // already received
        };
        Database.upsert(pos, Purchase_Order__c.External_Id__c, true);

        List<Purchase_Order_Line__c> lines = new List<Purchase_Order_Line__c>{
            newPOL('POL-1001-1', 'PO-1001', 'C-100', 2000, 0, 4.20),
            newPOL('POL-1002-1', 'PO-1002', 'C-300', 5000, 1000, 6.80),
            newPOL('POL-1003-1', 'PO-1003', 'C-200', 1000, 0, 11.40),
            newPOL('POL-1004-1', 'PO-1004', 'C-400', 3000, 0, 2.10),
            newPOL('POL-1005-1', 'PO-1005', 'C-100', 1500, 1500, 5.10),
            newPOL('POL-1006-1', 'PO-1006', 'C-100', 1000, 1000, 4.20)
        };
        Database.upsert(lines, Purchase_Order_Line__c.External_Id__c, true);
    }

    private static Purchase_Order__c newPO(String extId, String siteExt, String status, Integer daysAhead) {
        return new Purchase_Order__c(External_Id__c = extId, Name = extId,
            Supplier_Site__r = new Supplier_Site__c(External_Id__c = siteExt),
            Status__c = status, Expected_Delivery_Date__c = Date.today().addDays(daysAhead));
    }

    private static Purchase_Order_Line__c newPOL(String extId, String poExt, String compExt,
            Decimal qty, Decimal allocated, Decimal cost) {
        return new Purchase_Order_Line__c(External_Id__c = extId,
            Purchase_Order__r = new Purchase_Order__c(External_Id__c = poExt),
            Component__r = new Component__c(External_Id__c = compExt),
            Quantity__c = qty, Allocated_Qty__c = allocated, Unit_Cost__c = cost);
    }

    // ---------- Customer orders and lines (demand) ----------
    private static void upsertCustomerOrders() {
        List<Customer_Order__c> orders = new List<Customer_Order__c>{
            newCO('CO-5001', 'Apex Motors', 25, 250000),
            newCO('CO-5002', 'Zenith Appliances', 30, 180000),
            newCO('CO-5003', 'Orbit Robotics', 12, 320000),
            newCO('CO-5004', 'Helios Energy', 35, 90000),
            newCO('CO-5005', 'Nova Mobility', 20, 140000),
            newCO('CO-5006', 'Delta Wearables', 50, 60000)
        };
        Database.upsert(orders, Customer_Order__c.External_Id__c, true);

        List<Customer_Order_Line__c> lines = new List<Customer_Order_Line__c>{
            newCOL('COL-5001-1', 'CO-5001', 'C-100', 800),
            newCOL('COL-5001-2', 'CO-5001', 'C-300', 400),
            newCOL('COL-5002-1', 'CO-5002', 'C-100', 600),
            newCOL('COL-5002-2', 'CO-5002', 'C-200', 200),
            newCOL('COL-5002-3', 'CO-5002', 'C-400', 300),
            newCOL('COL-5003-1', 'CO-5003', 'C-100', 500),
            newCOL('COL-5003-2', 'CO-5003', 'C-500', 80),
            newCOL('COL-5004-1', 'CO-5004', 'C-300', 800),
            newCOL('COL-5005-1', 'CO-5005', 'C-200', 300),
            newCOL('COL-5005-2', 'CO-5005', 'C-400', 500),
            newCOL('COL-5006-1', 'CO-5006', 'C-400', 200)
        };
        Database.upsert(lines, Customer_Order_Line__c.External_Id__c, true);
    }

    private static Customer_Order__c newCO(String extId, String customer, Integer daysAhead, Decimal value) {
        return new Customer_Order__c(External_Id__c = extId, Name = extId, Customer_Name__c = customer,
            Status__c = 'Open', Required_Date__c = Date.today().addDays(daysAhead), Order_Value__c = value);
    }

    private static Customer_Order_Line__c newCOL(String extId, String orderExt, String compExt, Decimal qty) {
        return new Customer_Order_Line__c(External_Id__c = extId,
            Customer_Order__r = new Customer_Order__c(External_Id__c = orderExt),
            Component__r = new Component__c(External_Id__c = compExt),
            Required_Qty__c = qty);
    }
}