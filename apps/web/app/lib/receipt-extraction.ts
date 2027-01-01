export type ReceiptFields = { merchant: string; date: string; cents: number }
export type ReceiptExtractor = (image: Uint8Array, mime: string) => Promise<Partial<ReceiptFields>>

// The local workflow requires manual confirmation and sends no image to a third party.
export const manualExtraction: ReceiptExtractor = async () => ({})
