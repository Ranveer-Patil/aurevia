import {createContext,useContext} from 'react';
import type {Row,User} from './core';
export type Desk={user:User;hotel:Row;roles:string[];can:(...roles:string[])=>boolean;revision:number;refresh:()=>void;notify:(message:string)=>void};
export const DeskContext=createContext<Desk>(null!);
export const useDesk=()=>useContext(DeskContext);
