import { LightningElement } from 'lwc';
import CURRENCY from '@salesforce/i18n/currency';
import getSourcingDisruptions from '@salesforce/apex/SourcingController.getSourcingDisruptions';
import getEvaluations from '@salesforce/apex/SourcingController.getEvaluations';

const ELIGIBLE_COLUMNS = [
    { label: 'Rank', fieldName: 'rank', type: 'number', initialWidth: 70 },
    { label: 'Site', fieldName: 'siteName', wrapText: true },
    { label: 'Supplier', fieldName: 'supplierName', wrapText: true },
    { label: 'Total score', fieldName: 'totalScore', type: 'number', typeAttributes: { minimumFractionDigits: 2 },
      cellAttributes: { class: 'slds-text-title_bold' } },
    { label: 'Capacity', fieldName: 'capacityScore', type: 'number' },
    { label: 'Lead time', fieldName: 'leadScore', type: 'number' },
    { label: 'Reliability', fieldName: 'reliabilityScore', type: 'number' },
    { label: 'Cost', fieldName: 'costScore', type: 'number' },
    { label: 'Geography', fieldName: 'geographyScore', type: 'number' },
    { label: 'Unit cost', fieldName: 'unitCost', type: 'currency', typeAttributes: { currencyCode: CURRENCY } },
    { label: 'Lead (days)', fieldName: 'leadTimeDays', type: 'number' },
    { label: 'Distance (km)', fieldName: 'distanceKm', type: 'number' },
    { label: 'Estimated cost', fieldName: 'estimatedCost', type: 'currency', typeAttributes: { currencyCode: CURRENCY } },
    { label: 'On time', fieldName: 'onTime' }
];

const BREAKDOWN_COLUMNS = [
    { label: 'Criterion', fieldName: 'criterion' },
    { label: 'Value', fieldName: 'rawValue' },
    { label: 'Score (0 to 100)', fieldName: 'score', type: 'number' },
    { label: 'Weight (%)', fieldName: 'weightPercent', type: 'number' },
    { label: 'Points', fieldName: 'points', type: 'number', typeAttributes: { minimumFractionDigits: 2 } }
];

const REJECTED_COLUMNS = [
    { label: 'Site', fieldName: 'siteName', wrapText: true },
    { label: 'Supplier', fieldName: 'supplierName', wrapText: true },
    { label: 'City', fieldName: 'city' },
    { label: 'Why it was rejected', fieldName: 'reasons', wrapText: true }
];

export default class DrSupplierComparison extends LightningElement {
    eligibleColumns = ELIGIBLE_COLUMNS;
    breakdownColumns = BREAKDOWN_COLUMNS;
    rejectedColumns = REJECTED_COLUMNS;

    disruptionOptions = [];
    selectedId;
    evaluations = [];
    selectedPart;
    isLoading = false;
    errorMessage;

    get hasSelection() { return !!this.selectedId; }
    get hasParts() { return this.evaluations.length > 0; }
    get noShortage() { return !this.isLoading && !this.errorMessage && this.hasSelection && this.evaluations.length === 0; }
    get partOptions() {
        return this.evaluations.map((e) => ({ label: `${e.componentName} (short ${e.requiredQty})`, value: e.componentId }));
    }
    get current() { return this.evaluations.find((e) => e.componentId === this.selectedPart); }
    get shortageText() { return this.current ? `${this.current.requiredQty} units` : ''; }
    get needDateText() { return this.current && this.current.earliestNeedDate ? this.current.earliestNeedDate : 'not set'; }
    get hasRejected() { return this.current && this.current.rejected.length > 0; }
    get topName() { return this.current && this.current.eligible.length ? this.current.eligible[0].siteName : ''; }
    get topBreakdown() { return this.current && this.current.eligible.length ? this.current.eligible[0].breakdown : []; }

    get weightSummary() {
        if (!this.current || !this.current.eligible.length) { return ''; }
        return this.current.eligible[0].breakdown.map((b) => `${b.criterion} ${b.weightPercent}%`).join(', ');
    }

    get eligibleRows() {
        const scoreOf = (c, name) => {
            const found = c.breakdown.find((b) => b.criterion === name);
            return found ? found.score : null;
        };
        return this.current.eligible.map((c) => ({
            id: c.supplierComponentId, rank: c.rank, siteName: c.siteName, supplierName: c.supplierName,
            totalScore: c.totalScore, capacityScore: scoreOf(c, 'Capacity'), leadScore: scoreOf(c, 'Lead time'),
            reliabilityScore: scoreOf(c, 'Reliability'), costScore: scoreOf(c, 'Cost'),
            geographyScore: scoreOf(c, 'Geography'), unitCost: c.unitCost, leadTimeDays: c.leadTimeDays,
            distanceKm: c.distanceKm, estimatedCost: c.estimatedCost, onTime: c.meetsNeedDate ? 'Yes' : 'No'
        }));
    }

    get rejectedRows() {
        return this.current.rejected.map((c) => ({
            id: c.supplierComponentId, siteName: c.siteName, supplierName: c.supplierName, city: c.city,
            reasons: c.rejectionReasons.join('. ')
        }));
    }

    connectedCallback() {
        this.loadDisruptions();
    }

    async loadDisruptions() {
        try {
            const list = await getSourcingDisruptions();
            this.disruptionOptions = list.map((d) => ({
                label: `${d.Name} (${d.Severity__c}, ${d.Shortage_Component_Count__c} part(s) short)`, value: d.Id
            }));
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'Unknown error';
        }
    }

    handleSelect(event) {
        this.selectedId = event.detail.value;
        this.loadEvaluations();
    }

    handlePart(event) { this.selectedPart = event.detail.value; }

    async loadEvaluations() {
        if (!this.selectedId) { return; }
        this.isLoading = true;
        this.errorMessage = undefined;
        try {
            this.evaluations = await getEvaluations({ eventId: this.selectedId });
            this.selectedPart = this.evaluations.length ? this.evaluations[0].componentId : undefined;
        } catch (e) {
            this.errorMessage = e?.body?.message || e?.message || 'Unknown error';
            this.evaluations = [];
        } finally {
            this.isLoading = false;
        }
    }
}