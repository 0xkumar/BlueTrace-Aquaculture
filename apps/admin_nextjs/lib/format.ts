export const inr=(n:number)=>new Intl.NumberFormat('en-IN',{style:'currency',currency:'INR',maximumFractionDigits:0}).format(n);
export const num=(n:number)=>new Intl.NumberFormat('en-IN').format(n);
