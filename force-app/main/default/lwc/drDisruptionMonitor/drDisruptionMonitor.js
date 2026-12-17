import CURRENCY from '@salesforce/i18n/currency';
import { LightningElement, wire } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { getObjectInfo, getPicklistValues } from 'lightning/uiObjectInfoApi';
import DISRUPTION from '@salesforce/schema/Disruption_Event__c';
import SEVERITY from '@salesforce/schema/Disruption_Event__c.Severity__c';
import STATUS from '@salesforce/schema/Disruption_Event__c.Status__c';
import canRunIntegrations from '@salesforce/customPermission/Run_Integrations';
import getDisruptions from '@salesforce/apex/DisruptionController.getDisruptions';
import syncUsgs from '@salesforce/apex/DisruptionController.syncUsgs';

const SEVERITY_CLASS = {
    Critical: 'slds-text-color_error slds-text-title_bold',
    High: 'slds-text-color_error',
    Medium: 'slds-text-title_bold',
    Low: 'slds-text-color_success'
};

const COLUMNS = [
    { label: 'Event', fieldName: 'Name', type: 'button',
      typeAttributes: { label: { fieldName: 'Name' }, name: 'view', variant: 'base' }, wrapText: true },
    { label: 'Type', fieldName: 'Event_Type__c' },
    { label: 'Severity', fieldName: 'Severity__c', cellAttributes: { class: { fieldName: 'severityClass' } } },
    { label: 'Mag.', fieldName: 'Magnitude__c', type: 'number', initialWidth: 80,
      typeAttributes: { minimumFractionDigits: 1, maximumFractionDigits: 1 } },
    { label: 'Status', fieldName: 'Status__c' },
    { label: 'Source', fieldName: 'Source__c', initialWidth: 90 },
    { label: 'Event time', fieldName: 'Event_Time__c', type: 'date',
      typeAttributes: { year: 'numeric', month: 'short', day: '2-digit', hour: '2-digit', minute: '2-digit' } },
      { label: 'Exposed sites', fieldName: 'Exposed_Site_Count__c', type: 'number', initialWidth: 110 },
    { label: 'Revenue at risk', fieldName: 'Revenue_At_Risk__c', type: 'currency',typeAttributes: { currencyCode: CURRENCY }, initialWidth: 140 },
    { label: 'Location', fieldName: 'Location_Description__c', wrapText: true }
];

export default class DrDisruptionMonitor extends LightningElement {
    columns = COLUMNS;
    rows = [];
    isLoading = true;
    errorMessage;
    syncing = false;
    showCreate = false;
    searchTerm = '';
    severity = '';
    status = '';
    searchTimer;

    canRunIntegrations = canRunIntegrations;

    @wire(getObjectInfo, { objectApiName: DISRUPTION }) objectInfo;

    @wire(getPicklistValues, { recordTypeId: '$objectInfo.data.defaultRecordTypeId', fieldApiName: SEVERITY })
    severityValues;

    @wire(getPicklistValues, { recordTypeId: '$objectInfo.data.defaultRecordTypeId', fieldApiName: STATUS })
    statusValues;

    get severityOptions() { return this.toOptions(this.severityValues, 'All severities'); }
    get statusOptions() { return this.toOptions(this.statusValues, 'All statuses'); }

    toOptions(wireResult, allLabel) {
        const values = wireResult?.data?.values || [];
        return [{ label: allLabel, value: '' }, ...values.map((v) => ({ label: v.label, value: v.value }))];
    }

    get rowCount() { return this.rows.length; }
    get isEmpty() { return !this.isLoading && !this.errorMessage && this.rows.length === 0; }
    get newCount() { return this.rows.filter((r) => r.Status__c === 'New').length; }
    get activeCount() { return this.rows.filter((r) => r.Status__c === 'Active').length; }
    get highCount() {
        return this.rows.filter((r) => r.Severity__c === 'High' || r.Severity__c === 'Critical').length;
    }

    connectedCallback() {
        this.loadData();
    }

    async loadData() {
        this.isLoading = true;
        this.errorMessage = undefined;
        try {
            const data = await getDisruptions({
                searchTerm: this.searchTerm, severity: this.severity, status: this.status
            });
            this.rows = data.map((r) => ({ ...r, severityClass: SEVERITY_CLASS[r.Severity__c] || '' }));
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'Unknown error';
            this.rows = [];
        } finally {
            this.isLoading = false;
        }
    }

    handleSearch(event) {
        const value = event.target.value;
        clearTimeout(this.searchTimer);
        this.searchTimer = setTimeout(() => {
            this.searchTerm = value;
            this.loadData();
        }, 350);
    }

    handleSeverity(event) { this.severity = event.detail.value; this.loadData(); }
    handleStatus(event) { this.status = event.detail.value; this.loadData(); }

    handleRowAction(event) {
        this.dispatchEvent(new CustomEvent('select', { detail: { recordId: event.detail.row.Id } }));
    }

    openCreate() { this.showCreate = true; }
    closeCreate() { this.showCreate = false; }
    handleCreated() { this.showCreate = false; this.loadData(); }

    async handleSync() {
        this.syncing = true;
        try {
            const r = await syncUsgs();
            const summary = `${r.created} new, ${r.duplicatesSkipped} duplicates skipped, ${r.filtered} below threshold`;
            if (r.status === 'Failed') {
                this.toast('USGS sync failed', r.errorMessage, 'error');
            } else {
                this.toast(`USGS sync ${r.status.toLowerCase()}`, summary, r.status === 'Success' ? 'success' : 'warning');
            }
            await this.loadData();
        } catch (e) {
            this.toast('USGS sync not allowed', e?.body?.message || e?.message, 'error');
        } finally {
            this.syncing = false;
        }
    }

    toast(title, message, variant) {
        this.dispatchEvent(new ShowToastEvent({ title, message, variant }));
    }
}