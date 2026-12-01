export interface HotelRole {
  hotelId: string;
  hotelName: string;
  role: 'admin' | 'frontdesk' | 'billing' | 'inventory';
}

export interface AuthUser {
  id: string;
  staffId: string;
  username: string;
  staffName: string;
  hotelRoles: HotelRole[];
}

export interface AuthContext {
  user: AuthUser;
  staffId: string;
  tokenHash: string;
}

export interface AuthRequest {
  headers: Record<string, string | string[] | undefined>;
  auth?: AuthContext;
}
