public with sharing class ImpactService {

    public class ImpactException extends Exception {}

    public class ImpactResult {
        @AuraEnabled public Id disruptionId;
        @AuraEnabled public String scope;
        @AuraEnabled public Integer exposedSites = 0;
        @AuraEnabled public Integer impactedComponents = 0;
        @AuraEnabled public Integer shortageComponents = 0;
        @AuraEnabled public Integer affectedOrders = 0;
        @AuraEnabled public Decimal revenueAtRisk = 0;
        @AuraEnabled public String message;
    }

    private class Supply implements Comparable {
        public Date arrives;
        public Decimal qty;
        public Integer compareTo(Object other) {
            Supply o = (Supply) other;
            if (arrives < o.arrives) { return -1; }
            if (arrives > o.arrives) { return 1; }
            return 0;
        }
    }

    private class Demand implements Comparable {
        public Id orderId;
        public Decimal qty;
        public Date requiredDate;
        public Decimal orderValue;
        public Decimal shortage = 0;
        public Integer compareTo(Object other) {
            Demand o = (Demand) other;
            if (requiredDate < o.requiredDate) { return -1; }
            if (requiredDate > o.requiredDate) { return 1; }
            String mine = String.valueOf(orderId);
            String theirs = String.valueOf(o.orderId);
            return mine < theirs ? -1 : (mine > theirs ? 1 : 0);
        }
    }

    private static Decimal nz(Decimal value) { return value == null ? 0 : value; }

    private static String key(Id first, Id second) {
        return String.valueOf(first) + '|' + String.valueOf(second);
    }

    /**
     * Recalculates the impact of one disruption and replaces its Impact Records and Impact Orders.
     * confirmedOnly = true counts only sites a person confirmed; otherwise Potential and Confirmed sites count.
     */
    public static ImpactResult analyze(Id eventId, Boolean confirmedOnly) {
        Boolean onlyConfirmed = (confirmedOnly == true);
        ImpactResult result = new ImpactResult();
        result.disruptionId = eventId;
        result.scope = onlyConfirmed ? 'Confirmed only' : 'Potential and confirmed';

        // 1. The exposed sites
        Set<String> statuses = onlyConfirmed
            ? new Set<String>{ ExposureService.CONFIRMED }
            : new Set<String>{ ExposureService.POTENTIAL, ExposureService.CONFIRMED };
        Set<Id> exposedSites = new Set<Id>();
        for (Exposure_Record__c e : [
            SELECT Supplier_Site__c FROM Exposure_Record__c
            WHERE Disruption_Event__c = :eventId AND Exposure_Status__c IN :statuses WITH USER_MODE
        ]) {
            exposedSites.add(e.Supplier_Site__c);
        }
        result.exposedSites = exposedSites.size();
        if (exposedSites.isEmpty()) {
            deleteStale(eventId, new Set<String>(), new Set<String>());
            result.message = 'No exposed supplier sites for this scope. Run the exposure analysis first.';
            return result;
        }

        // 2. The impacted parts: parts the exposed sites can make, or have open orders for
        Set<Id> components = new Set<Id>();
        for (Supplier_Component__c sc : [
            SELECT Component__c FROM Supplier_Component__c WHERE Supplier_Site__c IN :exposedSites WITH USER_MODE
        ]) {
            components.add(sc.Component__c);
        }
        for (Purchase_Order_Line__c line : [
            SELECT Component__c FROM Purchase_Order_Line__c
            WHERE Purchase_Order__r.Supplier_Site__c IN :exposedSites
            AND Purchase_Order__r.Status__c IN ('Open', 'Shipped') WITH USER_MODE
        ]) {
            components.add(line.Component__c);
        }
        result.impactedComponents = components.size();
        if (components.isEmpty()) {
            deleteStale(eventId, new Set<String>(), new Set<String>());
            result.message = 'The exposed sites make no parts and have no open purchase orders.';
            return result;
        }

        // 3. Net stock per part: available minus reserved, over all inventory rows
        Map<Id, Decimal> netStock = new Map<Id, Decimal>();
        for (Inventory_Balance__c inv : [
            SELECT Component__c, Available_Qty__c, Reserved_Qty__c FROM Inventory_Balance__c
            WHERE Component__c IN :components WITH USER_MODE
        ]) {
            netStock.put(inv.Component__c, nz(netStock.get(inv.Component__c)) + nz(inv.Available_Qty__c) - nz(inv.Reserved_Qty__c));
        }

        // 4. Incoming supply: usable quantity is Quantity minus Allocated
        Map<Id, List<Supply>> supplyByPart = new Map<Id, List<Supply>>();
        Map<Id, Decimal> excludedByPart = new Map<Id, Decimal>();
        for (Purchase_Order_Line__c line : [
            SELECT Component__c, Quantity__c, Allocated_Qty__c,
                   Purchase_Order__r.Supplier_Site__c, Purchase_Order__r.Expected_Delivery_Date__c
            FROM Purchase_Order_Line__c
            WHERE Component__c IN :components AND Purchase_Order__r.Status__c IN ('Open', 'Shipped') WITH USER_MODE
        ]) {
            Decimal usable = nz(line.Quantity__c) - nz(line.Allocated_Qty__c);
            if (usable <= 0) { continue; }
            if (exposedSites.contains(line.Purchase_Order__r.Supplier_Site__c)) {
                excludedByPart.put(line.Component__c, nz(excludedByPart.get(line.Component__c)) + usable);
            } else {
                Supply s = new Supply();
                s.arrives = line.Purchase_Order__r.Expected_Delivery_Date__c;
                s.qty = usable;
                if (!supplyByPart.containsKey(line.Component__c)) {
                    supplyByPart.put(line.Component__c, new List<Supply>());
                }
                supplyByPart.get(line.Component__c).add(s);
            }
        }

        // 5. Demand: lines on Open customer orders
        Map<Id, List<Demand>> demandByPart = new Map<Id, List<Demand>>();
        for (Customer_Order_Line__c line : [
            SELECT Component__c, Required_Qty__c, Customer_Order__c,
                   Customer_Order__r.Required_Date__c, Customer_Order__r.Order_Value__c
            FROM Customer_Order_Line__c
            WHERE Component__c IN :components AND Customer_Order__r.Status__c = 'Open' WITH USER_MODE
        ]) {
            Demand d = new Demand();
            d.orderId = line.Customer_Order__c;
            d.qty = nz(line.Required_Qty__c);
            d.requiredDate = line.Customer_Order__r.Required_Date__c;
            d.orderValue = nz(line.Customer_Order__r.Order_Value__c);
            if (!demandByPart.containsKey(line.Component__c)) {
                demandByPart.put(line.Component__c, new List<Demand>());
            }
            demandByPart.get(line.Component__c).add(d);
        }

        // 6. Work out each part. Orders are served earliest first from one shared pool.
        Datetime now = Datetime.now();
        List<Impact_Record__c> partRecords = new List<Impact_Record__c>();
        Map<Id, Decimal> orderValue = new Map<Id, Decimal>();
        Map<Id, Date> orderDate = new Map<Id, Date>();
        Map<Id, Set<Id>> orderShortParts = new Map<Id, Set<Id>>();
        Map<Id, Decimal> orderShortQty = new Map<Id, Decimal>();

        for (Id partId : components) {
            List<Demand> lines = demandByPart.containsKey(partId) ? demandByPart.get(partId) : new List<Demand>();
            List<Supply> supplies = supplyByPart.containsKey(partId) ? supplyByPart.get(partId) : new List<Supply>();
            lines.sort();
            supplies.sort();

            Decimal net = nz(netStock.get(partId));
            Decimal pool = net;
            Decimal counted = 0;
            Decimal required = 0;
            Decimal shortage = 0;
            Decimal partRevenue = 0;
            Date earliest = null;
            Integer next = 0;
            Set<Id> shortOrders = new Set<Id>();

            for (Demand d : lines) {
                // bring in supply that arrives on or before this order's required date
                while (next < supplies.size() && supplies[next].arrives <= d.requiredDate) {
                    pool += supplies[next].qty;
                    counted += supplies[next].qty;
                    next++;
                }
                Decimal available = pool > 0 ? pool : 0;
                Decimal allocated = available < d.qty ? available : d.qty;
                d.shortage = d.qty - allocated;
                pool -= allocated;
                required += d.qty;
                shortage += d.shortage;
                if (d.shortage > 0) {
                    if (earliest == null || d.requiredDate < earliest) { earliest = d.requiredDate; }
                    if (shortOrders.add(d.orderId)) { partRevenue += d.orderValue; }
                    orderValue.put(d.orderId, d.orderValue);
                    orderDate.put(d.orderId, d.requiredDate);
                    orderShortQty.put(d.orderId, nz(orderShortQty.get(d.orderId)) + d.shortage);
                    if (!orderShortParts.containsKey(d.orderId)) { orderShortParts.put(d.orderId, new Set<Id>()); }
                    orderShortParts.get(d.orderId).add(partId);
                }
            }
            Decimal late = 0;
            for (Integer i = next; i < supplies.size(); i++) { late += supplies[i].qty; }

            partRecords.add(new Impact_Record__c(
                Disruption_Event__c = eventId, Component__c = partId, Unique_Key__c = key(eventId, partId),
                Required_Qty__c = required, Net_Available_Qty__c = net, Usable_Incoming_Qty__c = counted,
                Excluded_Incoming_Qty__c = nz(excludedByPart.get(partId)), Late_Incoming_Qty__c = late,
                Shortage_Qty__c = shortage, Affected_Order_Count__c = shortOrders.size(),
                Revenue_At_Risk__c = partRevenue, Earliest_Shortage_Date__c = earliest,
                Scope__c = result.scope, Calculated_At__c = now));
            if (shortage > 0) { result.shortageComponents++; }
        }

        // 7. One Impact Order per affected order: its value is counted once
        List<Impact_Order__c> orderRecords = new List<Impact_Order__c>();
        for (Id orderId : orderShortParts.keySet()) {
            orderRecords.add(new Impact_Order__c(
                Disruption_Event__c = eventId, Customer_Order__c = orderId, Unique_Key__c = key(eventId, orderId),
                Required_Date__c = orderDate.get(orderId), Revenue_At_Risk__c = orderValue.get(orderId),
                Shortage_Component_Count__c = orderShortParts.get(orderId).size(),
                Total_Shortage_Qty__c = orderShortQty.get(orderId)));
            result.revenueAtRisk += orderValue.get(orderId);
        }
        result.affectedOrders = orderRecords.size();

        // 8. Replace the old results with the new ones (derived data, written in system mode on purpose)
        Set<String> partKeys = new Set<String>();
        for (Impact_Record__c r : partRecords) { partKeys.add(r.Unique_Key__c); }
        Set<String> orderKeys = new Set<String>();
        for (Impact_Order__c o : orderRecords) { orderKeys.add(o.Unique_Key__c); }
        deleteStale(eventId, partKeys, orderKeys);
        Database.upsert(partRecords, Impact_Record__c.Unique_Key__c, true);
        Database.upsert(orderRecords, Impact_Order__c.Unique_Key__c, true);

        result.message = result.shortageComponents == 0
            ? 'No shortage: current stock and counted incoming supply cover every open order.'
            : result.shortageComponents + ' part(s) short, ' + result.affectedOrders + ' order(s) affected.';
        return result;
    }

    /** Removes results for parts or orders that are no longer affected. */
    private static void deleteStale(Id eventId, Set<String> keepPartKeys, Set<String> keepOrderKeys) {
        List<Impact_Record__c> oldParts = new List<Impact_Record__c>();
        for (Impact_Record__c r : [SELECT Id, Unique_Key__c FROM Impact_Record__c WHERE Disruption_Event__c = :eventId]) {
            if (!keepPartKeys.contains(r.Unique_Key__c)) { oldParts.add(r); }
        }
        List<Impact_Order__c> oldOrders = new List<Impact_Order__c>();
        for (Impact_Order__c o : [SELECT Id, Unique_Key__c FROM Impact_Order__c WHERE Disruption_Event__c = :eventId]) {
            if (!keepOrderKeys.contains(o.Unique_Key__c)) { oldOrders.add(o); }
        }
        delete oldParts;
        delete oldOrders;
    }
}