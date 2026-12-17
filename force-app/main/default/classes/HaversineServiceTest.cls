@IsTest
private class HaversineServiceTest {

    @IsTest
    static void samePointIsZero() {
        Assert.areEqual(0.00, HaversineService.distanceKm(24.8138, 120.9675, 24.8138, 120.9675));
    }

    @IsTest
    static void oneDegreeOnTheEquatorIs111Km() {
        Assert.areEqual(111.19, HaversineService.distanceKm(0, 0, 0, 1));
    }

    @IsTest
    static void halfWayRoundTheWorld() {
        Assert.areEqual(20015.09, HaversineService.distanceKm(0, 0, 0, 180));
    }

    @IsTest
    static void distanceIsTheSameBothWays() {
        Decimal there = HaversineService.distanceKm(24.8138, 120.9675, 22.6273, 120.3014);
        Decimal back = HaversineService.distanceKm(22.6273, 120.3014, 24.8138, 120.9675);
        Assert.areEqual(there, back);
        Assert.isTrue(Math.abs(there - 252.4) < 1.0, 'Hsinchu to Kaohsiung should be about 252 km, got ' + there);
    }

    @IsTest
    static void missingOrImpossibleCoordinatesAreRejected() {
        try {
            HaversineService.distanceKm(null, 0, 0, 0);
            Assert.fail('Expected exception for null');
        } catch (HaversineService.HaversineException e) {
            Assert.isTrue(e.getMessage().contains('required'));
        }
        try {
            HaversineService.distanceKm(91, 0, 0, 0);
            Assert.fail('Expected exception for latitude 91');
        } catch (HaversineService.HaversineException e) {
            Assert.isTrue(e.getMessage().contains('-90 to 90'));
        }
    }
}