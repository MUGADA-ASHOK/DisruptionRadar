public with sharing class ExposureController {

    public class ExposureRow {
        @AuraEnabled public Id id;
        @AuraEnabled public String name;
        @AuraEnabled public String siteName;
        @AuraEnabled public String supplierName;
        @AuraEnabled public String city;
        @AuraEnabled public String country;
        @AuraEnabled public Decimal distanceKm;
        @AuraEnabled public Decimal radiusKm;
        @AuraEnabled public String status;
        @AuraEnabled public String note;
        @AuraEnabled public Decimal latitude;
        @AuraEnabled public Decimal longitude;
        @AuraEnabled public List<String> allowedMoves;
    }

    @AuraEnabled
    public static List<ExposureRow> getExposures(Id eventId) {
        try {
            List<ExposureRow> rows = new List<ExposureRow>();
            for (Exposure_Record__c r : [
                SELECT Id, Name, Distance_Km__c, Radius_Km_Used__c, Exposure_Status__c, Status_Note__c,
                       Supplier_Site__r.Name, Supplier_Site__r.City__c, Supplier_Site__r.Country__c,
                       Supplier_Site__r.Latitude__c, Supplier_Site__r.Longitude__c,
                       Supplier_Site__r.Supplier__r.Name
                FROM Exposure_Record__c
                WHERE Disruption_Event__c = :eventId
                WITH USER_MODE ORDER BY Distance_Km__c ASC
            ]) {
                ExposureRow row = new ExposureRow();
                row.id = r.Id;
                row.name = r.Name;
                row.siteName = r.Supplier_Site__r.Name;
                row.supplierName = r.Supplier_Site__r.Supplier__r.Name;
                row.city = r.Supplier_Site__r.City__c;
                row.country = r.Supplier_Site__r.Country__c;
                row.distanceKm = r.Distance_Km__c;
                row.radiusKm = r.Radius_Km_Used__c;
                row.status = r.Exposure_Status__c;
                row.note = r.Status_Note__c;
                row.latitude = r.Supplier_Site__r.Latitude__c;
                row.longitude = r.Supplier_Site__r.Longitude__c;
                row.allowedMoves = ExposureService.allowedMoves(r.Exposure_Status__c);
                rows.add(row);
            }
            return rows;
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    @AuraEnabled
    public static ExposureService.ExposureResult runExposure(Id eventId) {
        requirePermission('Run_Analysis');
        try {
            return ExposureService.calculate(new Set<Id>{ eventId });
        } catch (Exception e) {
            throw toAura(e.getMessage());
        }
    }

    @AuraEnabled
    public static void setStatus(Id exposureId, String newStatus, String note) {
        requirePermission('Confirm_Disruption');
        try {
            ExposureService.changeStatus(exposureId, newStatus, note);
        } catch (Exception e) {
            throw toAura(e.getTypeName() + ': ' + e.getMessage() + ' | ' + e.getStackTraceString());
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