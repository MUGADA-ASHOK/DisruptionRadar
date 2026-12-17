import { LightningElement } from 'lwc';
import { NavigationMixin } from 'lightning/navigation';

// view: renders inside the shell. object: opens the standard list page. Neither: not built yet.
const NAV = [
    { key: 'command', label: 'Command Center', phase: 11 },
    { key: 'disruptions', label: 'Disruption Monitoring', view: true },
    { key: 'suppliers', label: 'Suppliers', object: 'Account' },
    { key: 'components', label: 'Components & Inventory', object: 'Component__c' },
     { key: 'comparison', label: 'Supplier Comparison', view: true },
    { key: 'comparison', label: 'Supplier Comparison', phase: 7 },
    { key: 'proposals', label: 'Response Proposals', phase: 8 },
    { key: 'approvals', label: 'Approval Center', phase: 9 },
    { key: 'agent', label: 'Agentforce Workspace', phase: 10 },
    { key: 'audit', label: 'Audit Timeline', phase: 9 },
    { key: 'integrations', label: 'Integration Monitoring', object: 'Integration_Log__c' }
];

export default class DrAppShell extends NavigationMixin(LightningElement) {
    activeKey = 'disruptions';
    selectedId;

    get navItems() {
        return NAV.map((n) => {
            const disabled = !n.view && !n.object;
            const active = n.key === this.activeKey;
            return {
                ...n,
                disabled,
                cssClass: 'dr-nav-btn' + (active ? ' dr-active' : '') + (disabled ? ' dr-disabled' : '')
            };
        });
    }

    get showMonitor() { return this.activeKey === 'disruptions' && !this.selectedId; }
    get showDetail() { return this.activeKey === 'disruptions' && !!this.selectedId; }
    get showImpact() { return this.activeKey === 'impact'; }
    get showComparison() { return this.activeKey === 'comparison'; }

    handleNav(event) {
        const item = NAV.find((n) => n.key === event.currentTarget.dataset.key);
        if (item.view) {
            this.activeKey = item.key;
            this.selectedId = undefined;
        } else if (item.object) {
            this[NavigationMixin.Navigate]({
                type: 'standard__objectPage',
                attributes: { objectApiName: item.object, actionName: 'list' },
                state: { filterName: 'Recent' }
            });
        }
    }

    handleSelect(event) { this.selectedId = event.detail.recordId; }
    handleBack() { this.selectedId = undefined; }
}