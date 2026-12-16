public with sharing class UsgsSyncScheduler implements Schedulable {

    public void execute(SchedulableContext sc) {
        System.enqueueJob(new UsgsSyncJob());
    }
}