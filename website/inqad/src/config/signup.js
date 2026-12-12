export const associationTypes = ['National', 'Interwilayas', 'Wilaya', 'Communal']

const names = 'Adrar,Chlef,Laghouat,Oum El Bouaghi,Batna,Béjaïa,Biskra,Béchar,Blida,Bouira,Tamanrasset,Tébessa,Tlemcen,Tiaret,Tizi Ouzou,Algiers,Djelfa,Jijel,Sétif,Saïda,Skikda,Sidi Bel Abbès,Annaba,Guelma,Constantine,Médéa,Mostaganem,M\'Sila,Mascara,Ouargla,Oran,El Bayadh,Illizi,Bordj Bou Arréridj,Boumerdès,El Tarf,Tindouf,Tissemsilt,El Oued,Khenchela,Souk Ahras,Tipaza,Mila,Aïn Defla,Naâma,Aïn Témouchent,Ghardaïa,Relizane,Timimoun,Bordj Badji Mokhtar,Ouled Djellal,Béni Abbès,In Salah,In Guezzam,Touggourt,Djanet,El M\'Ghair,El Meniaa'.split(',')
export const wilayas = names.map((n, i) => `${n} (${i + 1})`)

// key = form field name sent to the API
export const documents = [
  { key: 'receipt', icon: 'description', title: 'Association Registration Receipt (Récépissé d\'enregistrement)', short: 'Récépissé d\'enregistrement' },
  { key: 'statutes', icon: 'gavel', title: 'Association Statutes (Statuts)', short: 'Statuts' },
  { key: 'constitutiveMinutes', icon: 'assignment', title: 'Constitutive General Assembly Minutes (PV de l\'assemblée générale constitutive)', short: 'PV AG Constitutive' },
  { key: 'addressProof', icon: 'home_work', title: 'Headquarters Address Proof (Justificatif du siège)', short: 'Justificatif du siège' },
  { key: 'boardList', icon: 'groups', title: 'Founding Members and Executive Board List', short: 'Executive Board List' },
]
export const maxFileMB = 10
export const fileTypes = ['application/pdf', 'image/jpeg', 'image/png']
