-- ER Shift: give the cases their own patient pictures (app assets
-- assets/er_shift/art/patient_*.webp). Data only. A build that does not
-- know a picture shows its generic patient (ErArtwork.patientFor), so
-- older apps keep working.
update public.er_cases c
set body = jsonb_set(c.body, '{patient,image}', to_jsonb(m.image)),
    updated_at = now()
from (values
  ('inferior-stemi-nitrates', 'patient_old_man'),
  ('hypoglycemia-sulphonylurea', 'patient_old_woman'),
  ('anaphylaxis-peanuts', 'patient_young_man'),
  ('acute-asthma-exacerbation', 'patient_young_woman'),
  ('acute-pulmonary-edema', 'patient_old_woman'),
  ('hyperkalemia-ckd-peaked-t', 'patient_old_man'),
  ('stable-svt-avnrt', 'patient_young_woman'),
  ('dka-missed-insulin', 'patient_young_man'),
  ('acute-pericarditis', 'patient_young_man'),
  ('tension-pneumothorax', 'patient_injured_worker'),
  ('copd-exacerbation-hypercapnia', 'patient_breathless'),
  ('upper-gi-bleed-variceal', 'patient_farmer'),
  ('community-sepsis-pneumonia', 'patient_feverish'),
  ('status-epilepticus', 'patient_young_man'),
  ('bacterial-meningitis', 'patient_young_man'),
  ('acute-appendicitis-perforated', 'patient_young_woman'),
  ('organophosphate-poisoning', 'patient_farmer'),
  ('nstemi-high-risk', 'patient_old_woman'),
  ('unstable-af-rvr', 'patient_old_man'),
  ('complete-heart-block', 'patient_old_woman'),
  ('pulmonary-embolism-submassive', 'patient_breathless'),
  ('ischemic-stroke-tpa-window', 'patient_old_man'),
  ('subarachnoid-hemorrhage', 'patient_headache'),
  ('diabetic-hhs', 'patient_old_man'),
  ('severe-hyponatremia-seizure', 'patient_old_woman'),
  ('acute-cholecystitis-cholangitis', 'patient_belly_pain'),
  ('acute-pancreatitis-severe', 'patient_belly_pain'),
  ('ruptured-ectopic-pregnancy', 'patient_young_woman'),
  ('paracetamol-overdose', 'patient_young_woman'),
  ('opioid-overdose', 'patient_young_man'),
  ('carbon-monoxide-poisoning', 'patient_young_man'),
  ('acute-angle-closure-glaucoma', 'patient_old_woman'),
  ('testicular-torsion', 'patient_teen_boy'),
  ('massive-hemoptysis-tb', 'patient_breathless'),
  ('cardiac-tamponade', 'patient_generic'),
  ('massive-pe-thrombolysis', 'patient_generic'),
  ('thyroid-storm', 'patient_young_woman'),
  ('digoxin-toxicity', 'patient_old_man'),
  ('tca-overdose', 'patient_young_man'),
  ('eclampsia-seizure', 'patient_pregnant'),
  ('septic-shock-necrotizing-fasciitis', 'patient_feverish'),
  ('hepatic-encephalopathy-sbp', 'patient_belly_pain'),
  ('acute-mesenteric-ischemia', 'patient_belly_pain')
) as m(id, image)
where c.id = m.id
  and c.body ? 'patient';
