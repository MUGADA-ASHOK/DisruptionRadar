import { LightningElement, api } from 'lwc';
import { ShowToastEvent } from 'lightning/platformShowToastEvent';
import { notifyRecordUpdateAvailable } from 'lightning/uiRecordApi';
import CURRENCY from '@salesforce/i18n/currency';
import canRun from '@salesforce/customPermission/Run_Analysis';
import getAnalyzableDisruptions from '@salesforce/apex/ImpactController.getAnalyzableDisruptions';
import getImpactRecords from '@salesforce/apex/ImpactController.getImpactRecords';
import getImpactOrders from '@salesforce/apex/ImpactController.getImpactOrders';
import getAffectedPurchaseOrders from '@salesforce/apex/ImpactController.getAffectedPurchaseOrders';
import runImpact from '@salesforce/apex/ImpactController.runImpact';

const PART_COLUMNS = [
    { label: 'Part', fieldName: 'partName', wrapText: true },
    { label: 'Required', fieldName: 'required', type: 'number' },
    { label: 'Net stock', fieldName: 'net', type: 'number' },
    { label: 'Incoming counted', fieldName: 'counted', type: 'number' },
    { label: 'Incoming lost (exposed)', fieldName: 'excluded', type: 'number' },
    { label: 'Incoming too late', fieldName: 'late', type: 'number' },
    { label: 'Shortage', fieldName: 'shortage', type: 'number', cellAttributes: { class: { fieldName: 'shortageClass' } } },
    { label: 'Orders hit', fieldName: 'orders', type: 'number' },
    { label: 'Revenue (this part only)', fieldName: 'revenue', type: 'currency', typeAttributes: { currencyCode: CURRENCY } }
];

const ORDER_COLUMNS = [
    { label: 'Order', fieldName: 'orderName' },
    { label: 'Customer', fieldName: 'customer', wrapText: true },
    { label: 'Required date', fieldName: 'requiredDate', type: 'date-local' },
    { label: 'Parts short', fieldName: 'partsShort', type: 'number' },
    { label: 'Shortage units', fieldName: 'shortageUnits', type: 'number' },
    { label: 'Revenue at risk', fieldName: 'revenue', type: 'currency', typeAttributes: { currencyCode: CURRENCY } }
];

const PO_COLUMNS = [
    { label: 'Purchase order', fieldName: 'poName' },
    { label: 'Status', fieldName: 'status' },
    { label: 'Supplier', fieldName: 'supplierName', wrapText: true },
    { label: 'Site', fieldName: 'siteName', wrapText: true },
    { label: 'Part', fieldName: 'componentName', wrapText: true },
    { label: 'Usable qty', fieldName: 'usableQty', type: 'number' },
    { label: 'Expected', fieldName: 'expectedDate', type: 'date-local' }
];

export default class DrImpactAnalysis extends LightningElement {
    @api recordId;
    canRun = canRun;
    partColumns = PART_COLUMNS;
    orderColumns = ORDER_COLUMNS;
    poColumns = PO_COLUMNS;

    disruptionOptions = [];
    selectedId;
    confirmedOnly = false;
    parts = [];
    orders = [];
    pos = [];
    scope;
    calculatedAt;
    isLoading = false;
    running = false;
    errorMessage;

    get showHeader() { return !this.recordId; }
    get activeId() { return this.recordId || this.selectedId; }
    get hasSelection() { return !!this.activeId; }
    get isEmpty() { return !this.isLoading && !this.errorMessage && this.parts.length === 0; }
    get hasOrders() { return this.orders.length > 0; }
    get hasPos() { return this.pos.length > 0; }
    get partCount() { return this.parts.length; }
    get shortageCount() { return this.parts.filter((p) => p.shortage > 0).length; }
    get orderCount() { return this.orders.length; }
    get scopeText() { return this.scope || 'not calculated'; }
    get calculatedText() { return this.calculatedAt ? new Date(this.calculatedAt).toLocaleString() : 'never'; }

    get revenueText() {
        // Each Impact Order is one order, so adding them up counts every order once.
        const total = this.orders.reduce((sum, o) => sum + (o.revenue || 0), 0);
        return new Intl.NumberFormat(undefined, { style: 'currency', currency: CURRENCY, maximumFractionDigits: 0 }).format(total);
    }

    get bars() {
        const shortParts = this.parts.filter((p) => p.shortage > 0);
        const max = shortParts.reduce((m, p) => Math.max(m, p.shortage), 0);
        return shortParts.map((p) => ({
            id: p.id, label: p.partName, value: p.shortage,
            style: `width: ${max ? Math.round((p.shortage / max) * 100) : 0}%`
        }));
    }
    get hasBars() { return this.bars.length > 0; }

    connectedCallback() {
        if (this.recordId) {
            this.loadAll();
        } else {
            this.loadDisruptions();
        }
    }

    async loadDisruptions() {
        try {
            const list = await getAnalyzableDisruptions();
            this.disruptionOptions = list.map((d) => ({
                label: `${d.Name} (${d.Severity__c}, ${d.Exposed_Site_Count__c} sites)`, value: d.Id
            }));
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'Unknown error';
        }
    }

    handleSelect(event) {
        this.selectedId = event.detail.value;
        this.loadAll();
    }

    handleScope(event) { this.confirmedOnly = event.target.checked; }

    async loadAll() {
        if (!this.activeId) { return; }
        this.isLoading = true;
        this.errorMessage = undefined;
        try {
            const [partRows, orderRows, poRows] = await Promise.all([
                getImpactRecords({ eventId: this.activeId }),
                getImpactOrders({ eventId: this.activeId }),
                getAffectedPurchaseOrders({ eventId: this.activeId })
            ]);
            this.parts = partRows.map((r) => ({
                id: r.Id, partName: r.Component__r.Name, required: r.Required_Qty__c, net: r.Net_Available_Qty__c,
                counted: r.Usable_Incoming_Qty__c, excluded: r.Excluded_Incoming_Qty__c, late: r.Late_Incoming_Qty__c,
                shortage: r.Shortage_Qty__c, orders: r.Affected_Order_Count__c, revenue: r.Revenue_At_Risk__c,
                shortageClass: r.Shortage_Qty__c > 0 ? 'slds-text-color_error slds-text-title_bold' : ''
            }));
            this.scope = partRows.length ? partRows[0].Scope__c : undefined;
            this.calculatedAt = partRows.length ? partRows[0].Calculated_At__c : undefined;
            this.orders = orderRows.map((o) => ({
                id: o.Id, orderName: o.Customer_Order__r.Name, customer: o.Customer_Order__r.Customer_Name__c,
                requiredDate: o.Required_Date__c, partsShort: o.Shortage_Component_Count__c,
                shortageUnits: o.Total_Shortage_Qty__c, revenue: o.Revenue_At_Risk__c
            }));
            this.pos = poRows.map((p, i) => ({ id: `${p.poName}-${i}`, ...p }));
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'Unknown error';
        } finally {
            this.isLoading = false;
        }
    }

    async handleRun() {
        this.running = true;
        try {
            const result = await runImpact({ eventId: this.activeId, confirmedOnly: this.confirmedOnly });
            this.dispatchEvent(new ShowToastEvent({ title: 'Impact analysis finished', message: result.message, variant: 'success' }));
            await notifyRecordUpdateAvailable([{ recordId: this.activeId }]);
            await this.loadAll();
        } catch (e) {
            this.dispatchEvent(new ShowToastEvent({
                title: 'Impact analysis not run', message: e?.body?.message || e?.message, variant: 'error'
            }));
        } finally {
            this.running = false;
        }
    }
}