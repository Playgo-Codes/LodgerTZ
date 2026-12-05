export type Role = 'SYSTEM_ADMIN' | 'RECEPTIONIST' | 'LODGE_OWNER' | 'COUNCIL_OFFICER' | 'TRA_OFFICER'
export type AccountStatus = 'PENDING_VERIFICATION' | 'PENDING_APPROVAL' | 'ACTIVE' | 'SUSPENDED' | 'REJECTED' | 'DISABLED'
export type RoomStatus = 'Available' | 'Reserved' | 'Occupied' | 'Needs Cleaning' | 'Maintenance'

export interface Room {
  id: number
  number: string
  type: 'Single' | 'Double' | 'Deluxe'
  rateMinor: number
  status: RoomStatus
  lodgeId: string
}

export interface Lodge {
  id: string
  name: string
  region: string
  district: string
  council: string
  ward: string
  tin: string
  vrn: string
  licenseNumber: string
  capacity: number
  efdStatus: 'Connected' | 'Pending' | 'Not Configured'
  ownerName: string
}

export interface GuestStay {
  id: string
  lodgeId: string
  roomId: number
  guestName: string
  phone: string
  idType: 'NIDA' | 'Voter ID' | 'Passport' | 'Driving License'
  idNumber: string
  nationality: string
  residence: string
  purpose: string
  nights: number
  nightlyRateMinor: number
  amountPaidMinor: number
  method: string
  checkedInAt: string
  checkedOutAt?: string
}

export interface AuditLog {
  id: string
  action: string
  actorRole: Role
  lodgeId: string
  createdAt: string
}
