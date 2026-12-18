import { LightningElement } from 'lwc';
import CURRENCY from '@salesforce/i18n/currency';
import getMetrics from '@salesforce/apex/CommandCenterController.getMetrics';

export default class DrCommandCenter extends LightningElement {
    m; error;
    recentColumns = [
        { label: 'Disruption', fieldName: 'name', wrapText: true }, { label: 'Severity', fieldName: 'severity' },
        { label: 'Status', fieldName: 'status' }, { label: 'Exposed sites', fieldName: 'sites', type: 'number' },
        { label: 'Revenue at risk', fieldName: 'revenue', type: 'currency', typeAttributes: { currencyCode: CURRENCY } }
    ];
    pendingColumns = [
        { label: 'Proposal', fieldName: 'name' }, { label: 'Disruption', fieldName: 'disruption', wrapText: true },
        { label: 'Total cost', fieldName: 'cost', type: 'currency', typeAttributes: { currencyCode: CURRENCY } },
        { label: 'Submitted', fieldName: 'submitted', type: 'date' }
    ];
    get revenueText() {
        return new Intl.NumberFormat(undefined, { style: 'currency', currency: CURRENCY, maximumFractionDigits: 0 }).format(this.m.revenueAtRisk);
    }
    get recent() { return this.m.recent.map((d) => ({ id: d.Id, name: d.Name, severity: d.Severity__c, status: d.Status__c, sites: d.Exposed_Site_Count__c, revenue: d.Revenue_At_Risk__c })); }
    get pending() { return this.m.pending.map((p) => ({ id: p.Id, name: p.Name, disruption: p.Disruption_Event__r.Name, cost: p.Total_Cost__c, submitted: p.Submitted_At__c })); }
    get hasPending() { return this.m.pending.length > 0; }
    async connectedCallback() {
        try { this.m = await getMetrics(); } catch (e) { this.error = e?.body?.message || e?.message || 'Unknown error'; }
    }
}