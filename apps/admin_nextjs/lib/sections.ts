export type Section={slug:string;label:string;group:'Platform'|'Master data'|'Marketplace'|'Operations'|'Governance';icon:string;description:string;columns:string[];rowKey:keyof typeof import('./demo-data').rows|null};
export const sections:Section[]=[
 {slug:'expert-questions',label:'Ask Expert',group:'Operations',icon:'bell',description:'Community questions and replies.',columns:[],rowKey:null},
 {slug:'events-safety',label:'Events & Safety',group:'Master data',icon:'rules',description:'Publish event checklists with approved Do’s and Don’ts.',columns:[],rowKey:null},
 {slug:'technicians',label:'Technicians',group:'Governance',icon:'users',description:'Grant access to the questions and answers workspace.',columns:[],rowKey:null},
 {slug:'buyer-requests',label:'Buyer applications',group:'Marketplace',icon:'audit',description:'Approve buyers before they receive private harvest invitations.',columns:[],rowKey:null},
 {slug:'harvest-desk',label:'Harvest desk',group:'Operations',icon:'handshake',description:'Private buyer conversations, quotes and harvest confirmations.',columns:[],rowKey:null},
 {slug:'seed-traceability',label:'PL tracking',group:'Operations',icon:'egg',description:'Trace PL purchases to pond stocking and source quantities.',columns:[],rowKey:null},
 {slug:'overview',label:'Overview',group:'Platform',icon:'grid',description:'System health, operational exceptions and marketplace activity.',columns:[],rowKey:null},
 {slug:'users',label:'Users',group:'Platform',icon:'users',description:'Profiles, roles, account state and registered locations.',columns:['Name','Type','Status','Location','Joined'],rowKey:'users'},
 {slug:'farms',label:'Farms',group:'Platform',icon:'water',description:'Farm ownership, pond counts and account state.',columns:['Farm','Owner','Ponds','Location','Status'],rowKey:'farms'},
 {slug:'buyers',label:'Buyers',group:'Marketplace',icon:'store',description:'Buyer verification, species scope, ratings and marketplace status.',columns:['Company','Location','Species','Rating','Verification'],rowKey:'buyers'},
 {slug:'hatchery-requests',label:'Hatchery applications',group:'Marketplace',icon:'audit',description:'Approve or reject hatchery applications before marketplace publication.',columns:[],rowKey:null},
 {slug:'hatcheries',label:'Hatcheries',group:'Marketplace',icon:'egg',description:'Hatchery verification, availability scope and reputation.',columns:['Company','Location','Species','Rating','Verification'],rowKey:'hatcheries'},
 {slug:'feed-catalog',label:'Feed Catalog',group:'Master data',icon:'box',description:'Approved feed products and product lifecycle state.',columns:['Brand','Product','Stage','Species','Status'],rowKey:'feedCatalog'},
 {slug:'feed-prices',label:'Feed Prices',group:'Master data',icon:'money',description:'Versioned feed pricing used for price snapshots and estimates.',columns:['Product','Price','Effective from','Effective to','Status'],rowKey:'feedPrices'},
 {slug:'applications',label:'Applications',group:'Master data',icon:'drop',description:'Platform defaults shown before farm-specific custom applications.',columns:['Name','Default unit','Priority','Scope','Status'],rowKey:'applications'},
 {slug:'reference-prices',label:'Shrimp market prices',group:'Master data',icon:'chart',description:'Daily species/count reference prices used for estimated stock value.',columns:['Species','Count','Price/kg','Date','Market'],rowKey:'referencePrices'},
 {slug:'feed-rules',label:'Feeding rates',group:'Master data',icon:'rules',description:'Versioned biological feed rules. Publish only after domain approval.',columns:['Species','Shrimp weight','Feed %','Version','Status'],rowKey:'feedRules'},
 {slug:'reviews',label:'Reviews',group:'Governance',icon:'star',description:'Transaction-backed reviews and moderation queue.',columns:['Subject','Type','Rating','Dimensions','Status'],rowKey:'reviews'},
 {slug:'deals-harvests',label:'Sales & harvests',group:'Operations',icon:'handshake',description:'Commitments, reconciliation, disputes and completed harvests.',columns:['Pond','Farm','Buyer','Terms','State'],rowKey:'deals'},
 {slug:'reports',label:'Reports',group:'Operations',icon:'report',description:'Operational and marketplace reporting without casual private-data browsing.',columns:[],rowKey:null},
 {slug:'notifications',label:'Notifications',group:'Operations',icon:'bell',description:'Notification event definitions and priority controls.',columns:['Event','Recipient','Purpose','Status','Priority'],rowKey:'notifications'},
 {slug:'settings',label:'Settings',group:'Governance',icon:'settings',description:'Platform behavior, thresholds, feature flags and safety defaults.',columns:[],rowKey:null},
 {slug:'audit-log',label:'Audit Log',group:'Governance',icon:'audit',description:'Immutable view of security- and dispute-relevant actions.',columns:['When','Actor','Action','Entity','Summary'],rowKey:'audit'}
];
export function getSection(slug:string){return sections.find(s=>s.slug===slug);}
