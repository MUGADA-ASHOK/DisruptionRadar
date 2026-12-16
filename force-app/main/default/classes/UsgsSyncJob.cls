/** Queueable job that runs the USGS sync. Queueables are allowed to make callouts. */
public with sharing class UsgsSyncJob implements Queueable, Database.AllowsCallouts {

    public void execute(QueueableContext qc) {
        UsgsIngestionService.syncNow();
    }
}