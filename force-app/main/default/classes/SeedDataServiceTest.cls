@IsTest
private class SeedDataServiceTest {

    @IsTest
    static void runCreatesExpectedCounts() {
        SeedDataService.run();
        assertCounts();
    }

    @IsTest
    static void runTwiceCreatesNoDuplicates() {
        SeedDataService.run();
        SeedDataService.run();
        assertCounts();
    }

    private static void assertCounts() {
        Assert.areEqual(7, [SELECT COUNT() FROM Account WHERE External_Id__c LIKE 'SUP-%']);
        Assert.areEqual(5, [SELECT COUNT() FROM Component__c]);
        Assert.areEqual(8, [SELECT COUNT() FROM Supplier_Site__c]);
        Assert.areEqual(13, [SELECT COUNT() FROM Supplier_Component__c]);
        Assert.areEqual(10, [SELECT COUNT() FROM Supplier_Certification__c]);
        Assert.areEqual(6, [SELECT COUNT() FROM Inventory_Balance__c]);
        Assert.areEqual(6, [SELECT COUNT() FROM Purchase_Order__c]);
        Assert.areEqual(6, [SELECT COUNT() FROM Purchase_Order_Line__c]);
        Assert.areEqual(6, [SELECT COUNT() FROM Customer_Order__c]);
        Assert.areEqual(11, [SELECT COUNT() FROM Customer_Order_Line__c]);
    }
}