import type { Role } from './index'

type Table<Row> = {
  Row: Row
  Insert: Partial<Row>
  Update: Partial<Row>
  Relationships: []
}

export interface Database {
  public: {
    Tables: {
      lodges: Table<{
        id: string; name: string; region: string; district: string; council: string
        ward: string; tin: string; vrn: string | null; license_no: string
      }>
      profiles: Table<{
        user_id: string; role: Role; lodge_id: string | null
        council: string | null; ward: string | null; region: string | null
      }>
      rooms: Table<{
        id: string; lodge_id: string; number: string; room_type: string
        rate: number; status: string
      }>
      guests: Table<{
        id: string; lodge_id: string; full_name: string; phone: string | null
        id_type: string; id_number: string; residence: string | null
        nationality: string | null; purpose: string | null
      }>
      stays: Table<{
        id: string; lodge_id: string; room_id: string; guest_id: string
        check_in: string; expected_out: string; check_out: string | null
        rate: number; nights: number; created_by: string | null; request_id: string
      }>
      payments: Table<{
        id: string; lodge_id: string; stay_id: string; amount: number
        method: string; received_at: string; received_by: string | null; request_id: string
      }>
      audit_logs: Table<{
        id: number; lodge_id: string; actor: string | null; action: string
        entity_id: string | null; created_at: string
      }>
      returns: Table<{
        id: string; lodge_id: string; period: string; declared_turnover: number
        status: string; submitted_at: string | null
      }>
      statutory_rates: Table<{
        id: string; council: string; rate: number; effective_from: string
        effective_to: string | null; legal_source: string | null; verified: boolean
      }>
      inspections: Table<{
        id: string; lodge_id: string; officer: string; notes: string; created_at: string
      }>
      integration_events: Table<{
        id: string; lodge_id: string; provider: string; status: string; created_at: string
      }>
    }
    Views: Record<string, never>
    Functions: {
      check_in: {
        Args: {
          p_room: string; p_name: string; p_phone: string; p_id_type: string
          p_id_number: string; p_residence: string; p_nationality: string
          p_purpose: string; p_nights: number; p_request: string
        }
        Returns: string
      }
      record_payment: {
        Args: { p_stay: string; p_amount: number; p_method: string; p_request: string }
        Returns: string
      }
      check_out: { Args: { p_stay: string }; Returns: undefined }
      mark_clean: { Args: { p_room: string }; Returns: undefined }
      dashboard: {
        Args: { p_from: string; p_to: string }
        Returns: {
          lodge_id: string; lodge_name: string; rooms: number; occupied: number
          booked_turnover: number; cash_collected: number; booked_nights: number
        }[]
      }
      submit_return: {
        Args: { p_lodge: string; p_period: string; p_turnover: number }
        Returns: string
      }
    }
    Enums: { portal_role: Role }
    CompositeTypes: Record<string, never>
  }
}
