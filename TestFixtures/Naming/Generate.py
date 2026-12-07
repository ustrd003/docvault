"""Fictional text documents and semantic expectations, never reads personal PDFs."""
import json
from pathlib import Path
cases=[]
def add(id,category,lines,groups,date=None,group=None,pages=None):
 cases.append(dict(id=id,category=category,pages=pages or ['SYNTHETIC DOCUMENT - FICTIONAL TRANSACTION ONLY\n'+'\n'.join(lines)],requiredGroups=groups,expectedDate=date,comparisonGroup=group))
add('robot-mower','purchase',['Order Summary','Merchant: Example Outdoor Supply','Product: MeadowBot M240 Robot Mower','Model: M240','Purchase date: May 14, 2026','Total: USD 1399.00'],[['MeadowBot','M240'],['Mower'],['Receipt','Purchase','Order'],['May','2026-05']], '2026-05', 'outdoor-purchases')
add('same-merchant-printer','purchase',['Order Summary','Merchant: Example Outdoor Supply','Product: ForgeLayer F2 3D Printer','Model: F2','Purchase date: November 3, 2026','Total: USD 899.00'],[['ForgeLayer','F2'],['Printer'],['Receipt','Purchase','Order'],['November','2026-11']], '2026-11','outdoor-purchases')
for month,num in [('October','10'),('November','11'),('December','12')]:
 add('electric-'+num,'utility',['Invoice Summary','Issuer: Brightstream Energy','Service: Electricity','Billing period: '+month+' 2026','Statement date: January 2, 2027','Payment due: January 20, 2027','Total: USD 97.65'],[['Brightstream'],['Electric','Electricity'],['Bill','Invoice','Statement'],[month,'2026-'+num]],'2026-'+num,'electric-months')
add('multi-item','purchase',['Retail Receipt','Merchant: Example Market','Item: Apples','Item: Notebook','Item: Laundry detergent','Purchase date: March 8, 2026','Total: USD 29.25'],[['Market'],['Receipt','Purchase','Shopping'],['March','2026-03']], '2026-03')
add('vehicle-service','maintenance',['Service Invoice','Issuer: Example Auto Care','Vehicle: Trailway Rover','Service: Oil change','Service date: November 8, 2026'],[['Rover','Trailway'],['Oil'],['November','2026-11']], '2026-11')
add('investment','statement',['Monthly Statement','Issuer: Example Retirement Investments','Account type: 401k','Statement period: October 2026','Printed: November 5, 2026'],[['Retirement','401k'],['Statement'],['October','2026-10']], '2026-10')
add('insurance','policy',['Insurance Policy','Issuer: Example Mutual','Subject: Home insurance','Coverage period: June 1, 2026 to May 31, 2027','Policy number: PRIVATE-DEMO-123'],[['Home'],['Insurance','Policy'],['2026'],['2027']], '2026/2027')
add('tax','tax',['Tax Form','Issuer: Example Employer','Subject: W-2 Wage and Tax Statement','Tax year: 2025','Issued: January 20, 2026'],[['W-2','W2'],['2025']], '2025')
add('manual','manual',['Owners Manual','Manufacturer: MeadowBot','Product: MeadowBot M240 Robot Mower','Model: M240','Publication date: April 2024'],[['MeadowBot'],['M240'],['Manual']],None)
add('warranty','warranty',['Limited Warranty','Manufacturer: FrostPeak','Product: FrostPeak C30 Refrigerator','Model: C30','Coverage period: March 2026 to March 2028'],[['FrostPeak','C30'],['Warranty'],['2026'],['2028']], '2026/2028')
add('lab-report','medical',['Laboratory Report','Issuer: Example Diagnostic Laboratory','Subject: Complete Blood Count','Specimen date: September 9, 2026','Patient identifier: PRIVATE-DEMO-456'],[['Blood','CBC'],['September','2026-09']], '2026-09')
add('travel','reservation',['Reservation Confirmation','Issuer: Example Rail','Subject: Train journey to Sample City','Travel date: August 12, 2026','Booked: June 1, 2026','Reservation: PRIVATE-DEMO-789'],[['Rail','Train'],['Sample'],['August','2026-08']], '2026-08')
add('no-date','correspondence',['General Correspondence','Issuer: Example Neighborhood Association','Subject: Community Garden Guidelines','No publication or transaction date is stated.'],[['Garden'],['Guidelines']],None)
add('conflicting-dates','purchase',['Purchase Receipt','Merchant: Example Outdoor Supply','Product: MeadowBot M240 Robot Mower','Purchase date: May 14, 2026','Purchase date: June 14, 2026','The duplicate purchase-date fields conflict; neither is confirmed.'],[['MeadowBot','M240'],['Mower']],None)
pages=['SYNTHETIC DOCUMENT - FICTIONAL DATA ONLY\nReference appendix\nSupporting details for a product; identification is elsewhere.']*12
pages[9]='SYNTHETIC DOCUMENT - FICTIONAL DATA ONLY\nOrder Summary\nMerchant: Example Outdoor Supply\nProduct: MeadowBot M240 Robot Mower\nModel: M240\nPurchase date: May 14, 2026'
add('late-identification','purchase',[],[['MeadowBot','M240'],['Mower'],['Receipt','Purchase','Order'],['May','2026-05']], '2026-05',pages=pages)
add('cross-month','utility',['Utility Bill','Issuer: Clearbrook Water','Service: Water','Billing period: June 15, 2026 to July 14, 2026','Statement date: August 2, 2026'],[['Water'],['June','2026-06'],['July','2026-07']], '2026-06/2026-07')
add('legal','legal',['Contract','Issuer: Example Services','Subject: Garden Maintenance Agreement','Effective date: April 1, 2026'],[['Garden'],['Agreement','Contract'],['April','2026-04']], '2026-04')
add('software-license','license',['Software License','Issuer: Example Software','Product: SketchNest Pro 4','License key: PRIVATE-DEMO-ABC','No purchase or expiry date is stated.'],[['SketchNest'],['License']],None)
add('correspondence','correspondence',['Letter','Issuer: Example Neighborhood Association','Subject: Community Garden Opening','Document date: March 2, 2026'],[['Garden'],['Opening'],['March','2026-03']], '2026-03')
out=Path(__file__).with_name('fixtures.json');out.write_text(json.dumps({'schemaVersion':1,'fictional':True,'cases':cases},indent=2)+'\n')
print(len(cases),'fictional naming cases')
