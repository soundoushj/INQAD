// Form options for the Add Relief Resource page. Replace with API-provided lists if needed.
export const categories = ['Shelter & Blankets', 'Medical', 'Food & Water', 'Hygiene & Baby Care', 'Clothing', 'Other']
export const availability = [['in', 'In Stock — Available for APC'], ['low', 'Low Stock — Limited availability'], ['out', 'Out of Stock']]
export const unitTypes = ['Units / Kits', 'Packs', 'Boxes', 'Litres', 'Kilograms']
export const stockLabels = { in: 'In Stock', low: 'Low Stock', out: 'Out of Stock' }
// Used only to re-derive a status locally when the API does not return one after an adjustment.
export const lowStockBelow = 50
