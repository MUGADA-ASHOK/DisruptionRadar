public with sharing class ImpactController {

    public class AffectedPo {
        @AuraEnabled public String poName;
        @AuraEnabled public String status;
        @AuraEnabled public String supplierName;
        @AuraEnabled public String siteName;
        @AuraEnabled public String componentName;
        @AuraEnabled public Decimal usableQty;
        @AuraEnabled public Date expectedDate;
    }

    @AuraEnabled
    public static ImpactService.ImpactResult runImpact(Id eventId, Boolean confirmedOnly) {
        requirePermission('Run_Analysis');
        try {
            return ImpactService.analyze(eventId, confirmedOnly);
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    @AuraEnabled
    public static List<Impact_Record__c> getImpactRecords(Id eventId) {
        try {
            return [
                SELECT Id, Name, Component__c, Component__r.Name, Required_Qty__c, Net_Available_Qty__c,
                       Usable_Incoming_Qty__c, Excluded_Incoming_Qty__c, Late_Incoming_Qty__c, Shortage_Qty__c,
                       Affected_Order_Count__c, Revenue_At_Risk__c, Earliest_Shortage_Date__c, Scope__c, Calculated_At__c
                FROM Impact_Record__c WHERE Disruption_Event__c = :eventId
                WITH USER_MODE ORDER BY Shortage_Qty__c DESC, Component__r.Name
            ];
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    @AuraEnabled
    public static List<Impact_Order__c> getImpactOrders(Id eventId) {
        try {
            return [
                SELECT Id, Name, Customer_Order__c, Customer_Order__r.Name, Customer_Order__r.Customer_Name__c,
                       Required_Date__c, Revenue_At_Risk__c, Shortage_Component_Count__c, Total_Shortage_Qty__c
                FROM Impact_Order__c WHERE Disruption_Event__c = :eventId
                WITH USER_MODE ORDER BY Required_Date__c, Customer_Order__r.Name
            ];
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    /** Open or shipped purchase orders from exposed sites, shown so the user sees which supply is at risk. */
    @AuraEnabled
    public static List<AffectedPo> getAffectedPurchaseOrders(Id eventId) {
        try {
            List<AffectedPo> rows = new List<AffectedPo>();

            // Step 1: collect the exposed site Ids. A subquery inside IN cannot use a
            // relationship path on its left side, so we bind a set of Ids instead.
            Set<Id> exposedSites = new Set<Id>();
            for (Exposure_Record__c e : [
                SELECT Supplier_Site__c FROM Exposure_Record__c
                WHERE Disruption_Event__c = :eventId AND Exposure_Status__c != 'Cleared'
                WITH USER_MODE
            ]) {
                exposedSites.add(e.Supplier_Site__c);
            }

            // Step 2: find the purchase order lines for those sites.
            for (Purchase_Order_Line__c l : [
                SELECT Quantity__c, Allocated_Qty__c, Component__r.Name, Purchase_Order__r.Name,
                       Purchase_Order__r.Status__c, Purchase_Order__r.Expected_Delivery_Date__c,
                       Purchase_Order__r.Supplier_Site__r.Name,
                       Purchase_Order__r.Supplier_Site__r.Supplier__r.Name
                FROM Purchase_Order_Line__c
                WHERE Purchase_Order__r.Status__c IN ('Open', 'Shipped')
                AND Purchase_Order__r.Supplier_Site__c IN :exposedSites
                WITH USER_MODE ORDER BY Purchase_Order__r.Expected_Delivery_Date__c
            ]) {
                Decimal usable = (l.Quantity__c == null ? 0 : l.Quantity__c)
                    - (l.Allocated_Qty__c == null ? 0 : l.Allocated_Qty__c);
                AffectedPo po = new AffectedPo();
                po.poName = l.Purchase_Order__r.Name;
                po.status = l.Purchase_Order__r.Status__c;
                po.supplierName = l.Purchase_Order__r.Supplier_Site__r.Supplier__r.Name;
                po.siteName = l.Purchase_Order__r.Supplier_Site__r.Name;
                po.componentName = l.Component__r.Name;
                po.usableQty = usable;
                po.expectedDate = l.Purchase_Order__r.Expected_Delivery_Date__c;
                rows.add(po);
            }
            return rows;
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    /** Disruptions that already have exposure records, for the picker on the Impact Analysis screen. */
    @AuraEnabled
    public static List<Disruption_Event__c> getAnalyzableDisruptions() {
        try {
            return [
                SELECT Id, Name, Severity__c, Exposed_Site_Count__c FROM Disruption_Event__c
                WHERE Exposed_Site_Count__c > 0 WITH USER_MODE ORDER BY CreatedDate DESC LIMIT 50
            ];
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    private static void requirePermission(String permissionName) {
        if (!FeatureManagement.checkPermission(permissionName)) {
            throw toAura('You do not have the ' + permissionName + ' permission.');
        }
    }

    private static AuraHandledException toAura(String message) {
        AuraHandledException ex = new AuraHandledException(message);
        ex.setMessage(message);
        return ex;
    }
}