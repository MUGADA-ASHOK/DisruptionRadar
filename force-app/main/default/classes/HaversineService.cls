public with sharing class HaversineService {

    public class HaversineException extends Exception {}

    private static final Double EARTH_RADIUS_KM = 6371.0;
    private static final Double PI = 3.141592653589793;

    /** Great-circle distance in km, rounded to 2 decimals. */
    public static Decimal distanceKm(Decimal lat1, Decimal lon1, Decimal lat2, Decimal lon2) {
        if (lat1 == null || lon1 == null || lat2 == null || lon2 == null) {
            throw new HaversineException('Latitude and longitude are required for both points.');
        }
        if (Math.abs(lat1) > 90 || Math.abs(lat2) > 90 || Math.abs(lon1) > 180 || Math.abs(lon2) > 180) {
            throw new HaversineException('Latitude must be -90 to 90 and longitude -180 to 180.');
        }
        Double phi1 = lat1.doubleValue() * PI / 180.0;
        Double phi2 = lat2.doubleValue() * PI / 180.0;
        Double deltaPhi = (lat2.doubleValue() - lat1.doubleValue()) * PI / 180.0;
        Double deltaLambda = (lon2.doubleValue() - lon1.doubleValue()) * PI / 180.0;

        Double sinHalfPhi = Math.sin(deltaPhi / 2);
        Double sinHalfLambda = Math.sin(deltaLambda / 2);
        Double a = sinHalfPhi * sinHalfPhi
            + Math.cos(phi1) * Math.cos(phi2) * sinHalfLambda * sinHalfLambda;
        if (a < 0) { a = 0; }
        if (a > 1) { a = 1; }
        Double c = 2 * Math.atan2(Math.sqrt(a), Math.sqrt(1 - a));
        return Decimal.valueOf(EARTH_RADIUS_KM * c).setScale(2);
    }
}