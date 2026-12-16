@IsTest
private class UsgsIngestionServiceTest {

    private class FeedMock implements HttpCalloutMock {
        private Integer statusCode;
        private String body;
        FeedMock(Integer statusCode, String body) {
            this.statusCode = statusCode;
            this.body = body;
        }
        public HttpResponse respond(HttpRequest req) {
            HttpResponse res = new HttpResponse();
            res.setStatusCode(statusCode);
            res.setHeader('Content-Type', 'application/json');
            res.setBody(body);
            return res;
        }
    }

    private static Map<String, Object> feature(String id, Decimal mag, String place) {
        return new Map<String, Object>{
            'id' => id,
            'properties' => new Map<String, Object>{
                'mag' => mag,
                'place' => place,
                'time' => Datetime.now().addHours(-2).getTime(),
                'url' => 'https://earthquake.usgs.gov/earthquakes/eventpage/' + id
            },
            'geometry' => new Map<String, Object>{
                'coordinates' => new List<Object>{ 120.9, 24.8, 10 }
            }
        };
    }

    private static String feed(List<Map<String, Object>> features) {
        return JSON.serialize(new Map<String, Object>{
            'type' => 'FeatureCollection', 'features' => features
        });
    }

    @TestSetup
    static void setup() {
        insert new Disruption_Event__c(
            Name = 'Existing quake', Event_Type__c = 'Earthquake', Severity__c = 'Medium',
            Latitude__c = 10, Longitude__c = 10, Event_Time__c = Datetime.now().addDays(-1),
            Source__c = 'USGS', External_Id__c = 'USGS:dup1', Status__c = 'New');
    }

    @IsTest
    static void createsOnlyEventsAtOrAboveThreshold() {
        String body = feed(new List<Map<String, Object>>{
            feature('us1', 5.2, 'near Hsinchu'), feature('us2', 4.5, 'boundary'), feature('us3', 4.4, 'too small')
        });
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, body));
        Test.startTest();
        UsgsIngestionService.IngestionResult r = UsgsIngestionService.sync(4.5);
        Test.stopTest();

        Assert.areEqual('Success', r.status);
        Assert.areEqual(3, r.received);
        Assert.areEqual(2, r.created);
        Assert.areEqual(1, r.filtered);
        Disruption_Event__c ev = [SELECT Severity__c, Source__c, Event_Type__c, Magnitude__c
                                  FROM Disruption_Event__c WHERE External_Id__c = 'USGS:us1'];
        Assert.areEqual('Medium', ev.Severity__c);
        Assert.areEqual('USGS', ev.Source__c);
        Assert.areEqual('Earthquake', ev.Event_Type__c);
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c WHERE Status__c = 'Success']);
    }

    @IsTest
    static void skipsExistingEventsAndNeverDuplicates() {
        String body = feed(new List<Map<String, Object>>{
            feature('dup1', 6.0, 'already stored'), feature('new1', 6.0, 'brand new'), feature('new1', 6.0, 'repeated in feed')
        });
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, body));
        Test.startTest();
        UsgsIngestionService.IngestionResult r = UsgsIngestionService.sync(4.5);
        Test.stopTest();

        Assert.areEqual(1, r.created);
        Assert.areEqual(2, r.duplicatesSkipped);
        Assert.areEqual(2, [SELECT COUNT() FROM Disruption_Event__c]); // setup record + new1
    }

    @IsTest
    static void http500IsLoggedAndDoesNotThrow() {
        Test.setMock(HttpCalloutMock.class, new FeedMock(500, 'Server error'));
        Test.startTest();
        UsgsIngestionService.IngestionResult r = UsgsIngestionService.sync(4.5);
        Test.stopTest();

        Assert.areEqual('Failed', r.status);
        Assert.areEqual(0, r.created);
        Integration_Log__c log = [SELECT Status__c, Http_Status__c, Error_Message__c FROM Integration_Log__c LIMIT 1];
        Assert.areEqual('Failed', log.Status__c);
        Assert.areEqual(500, log.Http_Status__c);
        Assert.isTrue(log.Error_Message__c.contains('500'));
    }

    @IsTest
    static void malformedJsonIsLoggedAndDoesNotThrow() {
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, 'this is not json'));
        Test.startTest();
        UsgsIngestionService.IngestionResult r = UsgsIngestionService.sync(4.5);
        Test.stopTest();

        Assert.areEqual('Failed', r.status);
        Assert.areEqual(1, [SELECT COUNT() FROM Integration_Log__c WHERE Status__c = 'Failed']);
    }

    @IsTest
    static void bulkFeedWithOneBadFeedIsPartial() {
        List<Map<String, Object>> features = new List<Map<String, Object>>();
        for (Integer i = 0; i < 200; i++) {
            features.add(feature('bulk' + i, 5.0, 'bulk ' + i));
        }
        // A feature with no geometry must be skipped, not crash the run
        features.add(new Map<String, Object>{
            'id' => 'bad', 'properties' => new Map<String, Object>{ 'mag' => 6.0 }
        });
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, feed(features)));
        Test.startTest();
        UsgsIngestionService.IngestionResult r = UsgsIngestionService.sync(4.5);
        Test.stopTest();

        Assert.areEqual('Partial', r.status);
        Assert.areEqual(200, r.created);
        Assert.areEqual(1, r.invalid);
    }

    @IsTest
    static void queueableAndScheduleWork() {
        Test.setMock(HttpCalloutMock.class, new FeedMock(200, feed(new List<Map<String, Object>>{ feature('job1', 5.5, 'job') })));
        Test.startTest();
        System.enqueueJob(new UsgsSyncJob());
        Test.stopTest();
        Assert.isTrue([SELECT COUNT() FROM Integration_Log__c] >= 1);

        Id jobId = System.schedule('DR test schedule', '0 0 12 * * ?', new UsgsSyncScheduler());
        Assert.isNotNull(jobId);
    }
}
