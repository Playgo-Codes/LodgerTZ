import { create } from 'zustand'
import { persist } from 'zustand/middleware'
import type { AccountStatus, AuditLog, GuestStay, Lodge, Role, Room } from '../types'
import type { AuthProfile } from '../lib/supabase'

interface AppState {
  role: Role | null
  accountStatus: AccountStatus | null
  authReady: boolean
  authMode: 'demo' | 'supabase' | null
  authError: string | null
  lodgeId: string
  lodges: Lodge[]
  rooms: Room[]
  stays: GuestStay[]
  auditLogs: AuditLog[]
  loginDemo: (role: Role) => void
  setAuthenticatedProfile: (profile: AuthProfile) => void
  setAuthReady: (ready: boolean) => void
  setAuthError: (message: string | null) => void
  logout: () => void
  checkIn: (stay: GuestStay) => void
  recordPayment: (stayId: string, amountMinor: number) => void
  checkOut: (stayId: string) => void
  setRoomStatus: (roomId: number, status: Room['status']) => void
}

export const lodges: Lodge[] = [
  { id: 'mlimani', name: 'Mlimani View Lodge', region: 'Dar es Salaam', district: 'Kinondoni', council: 'Kinondoni Municipal', ward: 'Sinza', tin: '104-829-311', vrn: '40-001234-D', licenseNumber: 'HOSP-DSM-001', capacity: 24, efdStatus: 'Pending', ownerName: 'Grace Mushi' },
  { id: 'karibu', name: 'Karibu Guest House', region: 'Dar es Salaam', district: 'Ilala', council: 'Ilala Municipal', ward: 'Kariakoo', tin: '105-829-312', vrn: '40-001235-D', licenseNumber: 'HOSP-DSM-002', capacity: 18, efdStatus: 'Not Configured', ownerName: 'Hamisi Juma' },
  { id: 'safina', name: 'Safina Mini Hotel', region: 'Dar es Salaam', district: 'Ilala', council: 'Ilala Municipal', ward: 'Ilala', tin: '106-829-313', vrn: '40-001236-D', licenseNumber: 'HOSP-DSM-003', capacity: 30, efdStatus: 'Connected', ownerName: 'Fatma Ally' },
  { id: 'highlands', name: 'Highlands Rest Inn', region: 'Njombe', district: 'Njombe', council: 'Makambako Town', ward: 'Makambako', tin: '107-829-314', vrn: 'Not VAT registered', licenseNumber: 'HOSP-NJ-004', capacity: 16, efdStatus: 'Not Configured', ownerName: 'Emmanuel Kihwele' },
  { id: 'pwani', name: 'Pwani Breeze Lodge', region: 'Dar es Salaam', district: 'Kigamboni', council: 'Kigamboni Municipal', ward: 'Tungi', tin: '108-829-315', vrn: '40-001238-D', licenseNumber: 'HOSP-DSM-005', capacity: 20, efdStatus: 'Pending', ownerName: 'Mwanaisha Omari' },
  { id: 'dodoma', name: 'Dodoma Central Inn', region: 'Dodoma', district: 'Dodoma', council: 'Dodoma City', ward: 'Dodoma Urban', tin: '109-829-316', vrn: '40-001239-D', licenseNumber: 'HOSP-DD-006', capacity: 28, efdStatus: 'Connected', ownerName: 'Asha Mrema' }
]

const roomTypes: Room['type'][] = ['Single', 'Double', 'Deluxe']
const initialRooms: Room[] = Array.from({ length: 24 }, (_, i) => ({
  id: i + 101,
  number: String(i + 101),
  type: roomTypes[i % 3],
  rateMinor: [2500000, 3500000, 5500000][i % 3],
  status: i % 7 === 0 ? 'Occupied' : i % 9 === 0 ? 'Needs Cleaning' : 'Available',
  lodgeId: 'mlimani'
}))

const seedStays: GuestStay[] = [
  { id: 'stay-demo-1', lodgeId: 'mlimani', roomId: 101, guestName: 'Amina Said', phone: '+255 700 000 001', idType: 'NIDA', idNumber: 'DEMO-NIDA-001', nationality: 'Tanzania', residence: 'Dar es Salaam', purpose: 'Business', nights: 2, nightlyRateMinor: 2500000, amountPaidMinor: 2500000, method: 'M-Pesa', checkedInAt: new Date().toISOString() }
]

export const useAppStore = create<AppState>()(persist((set, get) => ({
  role: null,
  accountStatus: null,
  authReady: false,
  authMode: null,
  authError: null,
  lodgeId: 'mlimani',
  lodges,
  rooms: initialRooms,
  stays: seedStays,
  auditLogs: [],
  loginDemo: (role) => set({ role, accountStatus: 'ACTIVE', lodgeId: 'mlimani', authMode: 'demo', authError: null }),
  setAuthenticatedProfile: (profile) => set({
    role: profile.role,
    accountStatus: profile.accountStatus,
    lodgeId: profile.lodgeId ?? '',
    authMode: 'supabase',
    authError: null
  }),
  setAuthReady: (authReady) => set({ authReady }),
  setAuthError: (authError) => set({ authError }),
  logout: () => set({ role: null, accountStatus: null, lodgeId: '', authMode: null }),
  checkIn: (stay) => set((state) => ({
    stays: [...state.stays, stay],
    rooms: state.rooms.map((room) => room.id === stay.roomId ? { ...room, status: 'Occupied' } : room),
    auditLogs: [{ id: crypto.randomUUID(), action: `Guest checked into room ${stay.roomId}`, actorRole: state.role ?? 'RECEPTIONIST', lodgeId: stay.lodgeId, createdAt: new Date().toISOString() }, ...state.auditLogs]
  })),
  recordPayment: (stayId, amountMinor) => set((state) => ({
    stays: state.stays.map((stay) => stay.id === stayId ? { ...stay, amountPaidMinor: stay.amountPaidMinor + amountMinor } : stay),
    auditLogs: [{ id: crypto.randomUUID(), action: `Partial payment recorded: ${amountMinor}`, actorRole: state.role ?? 'RECEPTIONIST', lodgeId: get().lodgeId, createdAt: new Date().toISOString() }, ...state.auditLogs]
  })),
  checkOut: (stayId) => set((state) => {
    const stay = state.stays.find((item) => item.id === stayId)
    return {
      stays: state.stays.map((item) => item.id === stayId ? { ...item, checkedOutAt: new Date().toISOString() } : item),
      rooms: stay ? state.rooms.map((room) => room.id === stay.roomId ? { ...room, status: 'Needs Cleaning' } : room) : state.rooms,
      auditLogs: [{ id: crypto.randomUUID(), action: `Guest checked out of room ${stay?.roomId ?? ''}`, actorRole: state.role ?? 'RECEPTIONIST', lodgeId: state.lodgeId, createdAt: new Date().toISOString() }, ...state.auditLogs]
    }
  }),
  setRoomStatus: (roomId, status) => set((state) => ({ rooms: state.rooms.map((room) => room.id === roomId ? { ...room, status } : room) }))
}), {
  name: 'lodgeledger-demo',
  partialize: (state) => ({
    lodgeId: state.lodgeId,
    lodges: state.lodges,
    rooms: state.rooms,
    stays: state.stays,
    auditLogs: state.auditLogs
  }),
  merge: (persistedState, currentState) => ({
    ...currentState,
    ...(persistedState as Partial<AppState>),
    role: null,
    accountStatus: null,
    authReady: false,
    authMode: null,
    authError: null
  })
}))
