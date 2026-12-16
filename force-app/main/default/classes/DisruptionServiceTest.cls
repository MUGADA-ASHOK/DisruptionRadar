@IsTest
private class DisruptionServiceTest {

    private static Disruption_Event__c newEvent(String status) {
        Disruption_Event__c ev = new Disruption_Event__c(
            Name = 'Test event', Event_Type__c = 'Flood', Severity__c = 'Low',
            Latitude__c = 1, Longitude__c = 1, Event_Time__c = Datetime.now().addHours(-1),
            Source__c = 'Manual', External_Id__c = 'MANUAL:' + String.valueOf(Math.random()), Status__c = status);
        insert ev;
        return ev;
    }

    @IsTest
    static void severityBoundaries() {
        Assert.areEqual('Low', DisruptionService.severityForMagnitude(4.9));
        Assert.areEqual('Medium', DisruptionService.severityForMagnitude(5.0));
        Assert.areEqual('Medium', DisruptionService.severityForMagnitude(5.9));
        Assert.areEqual('High', DisruptionService.severityForMagnitude(6.0));
        Assert.areEqual('High', DisruptionService.severityForMagnitude(6.9));
        Assert.areEqual('Critical', DisruptionService.severityForMagnitude(7.0));
        Assert.areEqual('Low', DisruptionService.severityForMagnitude(null));
    }

    @IsTest
    static void validTransitionsSucceed() {
        Disruption_Event__c ev = newEvent('New');
        DisruptionService.changeStatus(ev.Id, 'Under Review');
        DisruptionService.changeStatus(ev.Id, 'Active');
        DisruptionService.changeStatus(ev.Id, 'Resolved');
        Assert.areEqual('Resolved', [SELECT Status__c FROM Disruption_Event__c WHERE Id = :ev.Id].Status__c);
    }

    @IsTest
    static void invalidTransitionsAreBlocked() {
        Disruption_Event__c ev = newEvent('New');
        try {
            DisruptionService.changeStatus(ev.Id, 'Active'); // skips Under Review
            Assert.fail('Expected exception');
        } catch (DisruptionService.DisruptionException e) {
            Assert.isTrue(e.getMessage().contains('Cannot move'));
        }
        Disruption_Event__c done = newEvent('Resolved');
        try {
            DisruptionService.changeStatus(done.Id, 'Active'); // final state
            Assert.fail('Expected exception');
        } catch (DisruptionService.DisruptionException e) {
            Assert.isTrue(e.getMessage().contains('Cannot move'));
        }
    }

    @IsTest
    static void blankInputIsRejected() {
        try {
            DisruptionService.changeStatus(null, 'Active');
            Assert.fail('Expected exception');
        } catch (DisruptionService.DisruptionException e) {
            Assert.isTrue(e.getMessage().contains('required'));
        }
    }
}