/* Conservative before/after comparison for browser/WebView specimen reports. */
(function(root,factory){const api=factory();if(typeof module==='object'&&module.exports)module.exports=api;if(root)root.OmniFontFontSpecimenCompare=api;})(typeof globalThis!=='undefined'?globalThis:this,function(){
'use strict';
function compare(before,after){
 if(!before||!after||before.schema!=='omnifont.font-specimen-evidence.v1'||after.schema!=='omnifont.font-specimen-evidence.v1')throw new Error('Expected two font specimen evidence reports');
 const keys=['testSurface','userAgent','language','devicePixelRatio','selectedFamily'];
 const differences=keys.filter(k=>before[k]!==after[k]).map(k=>({field:k,before:before[k]??null,after:after[k]??null}));
 const sameWeights=JSON.stringify(before.testedWeights||[])===JSON.stringify(after.testedWeights||[]);
 if(!sameWeights)differences.push({field:'testedWeights',before:before.testedWeights||[],after:after.testedWeights||[]});
 const checkChanges=[];
 const weights=new Set([...Object.keys(before.fontChecks||{}),...Object.keys(after.fontChecks||{})]);
 weights.forEach(weight=>{const a=before.fontChecks&&before.fontChecks[weight],b=after.fontChecks&&after.fontChecks[weight];if(a!==b)checkChanges.push({weight:Number(weight),before:a??null,after:b??null});});
 return {schema:'omnifont.font-specimen-comparison.v1',readOnly:true,comparable:differences.length===0,conditionDifferences:differences,fontCheckChanges:checkChanges,beforeCapturedAt:before.capturedAt||null,afterCapturedAt:after.capturedAt||null,interpretation:'Differences describe browser/WebView CSS font-check observations only. They do not establish system font replacement success, native Typeface selection, or third-party app behavior.',nativeTypefaceSelection:'not-established',glyphRendering:'visual-inspection-required'};
}
return {compare,version:'1.0.0'};
});
