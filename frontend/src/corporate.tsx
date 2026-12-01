import {useState} from 'react';
import {Link,useNavigate} from 'react-router-dom';
import {ArrowRight,Building2,Copy,Plus,ShieldCheck} from 'lucide-react';
import {api,CommandClient,setGuestToken,type Row} from './core';
import {useDesk} from './context';
import {Badge,Brand,Button,ErrorBox,Heading,Load,Modal,Pager,Table,useData} from './ui';

export function CorporateAccounts(){
 const {hotel,revision,refresh}=useDesk();
 const base=`/hotels/${hotel.id}/corporate-accounts`;
 const [offset,setOffset]=useState(0);
 const state=useData(`${base}?limit=25&offset=${offset}`,revision);
 const [create,setCreate]=useState(false);
 const [invitation,setInvitation]=useState<Row|null>(null);
 const [selected,setSelected]=useState<Row|null>(null);
 const [history,setHistory]=useState<Row|null>(null);
 const [busy,setBusy]=useState(false);
 const [error,setError]=useState<unknown>(null);
 const [copied,setCopied]=useState(false);
 const [client]=useState(()=>new CommandClient());
 async function issue(customer:string){
  setError(null);setBusy(true);setCopied(false);
  try{setInvitation(await api(`${base}/${customer}/invitation`,{method:'POST',body:'{}'}));refresh()}
  catch(e){setError(e)}finally{setBusy(false)}
 }
 return <>
  <Heading eyebrow="CORPORATE RELATIONSHIPS" title="Business stays. Personally approved." description="Verify the company and its representative, then invite them to a dedicated company account.">
   <Button onClick={()=>{setError(null);setCreate(true)}}><Plus size={16}/>Verify a company</Button>
  </Heading>
  <div className="notice corporate-notice"><ShieldCheck size={21}/><p>Property administrators approve corporate access. One authorized representative manages the company’s stays across Aurevia. An invitation is valid for 48 hours and can be used once.</p></div>
  {!create&&!selected&&<ErrorBox error={error}/>}
  <div className="panel"><Load state={state}>{d=><>
   <Table rows={d.items} columns={[
    {key:'company_name',label:'Company',render:r=><><strong>{r.company_name}</strong><small className="block-note">{r.contact_name}</small></>},
    {key:'email',label:'Representative email'},
    {key:'status',label:'Portal access',render:r=><Badge value={r.status}/>},
    {key:'actions',label:'Manage',render:r=><div className="corporate-actions">
     {r.status==='awaiting_activation'&&<Button secondary disabled={busy} onClick={()=>issue(r.id)}>{r.invitation_expires_at?'Replace invitation':'Issue invitation'}</Button>}
     <button className="text-button" disabled={busy} onClick={()=>{setSelected(r);setError(null)}}>{r.status==='suspended'?'Resume access':'Suspend access'}</button>
     <button className="text-button" onClick={()=>setHistory(r)}>Activity</button>
    </div>}
   ]}/><Pager total={d.total} offset={offset} onChange={setOffset}/>
  </>}</Load></div>
  <p className="helper">This creates a new corporate billing account. Existing individual logins and historical customer records are never converted or claimed by matching an email. Use a work email that does not already have portal access.</p>
  {create&&<Modal title="Approve a corporate account" subtitle="Record your verification before enabling an invitation." onClose={()=>{if(!busy)setCreate(false)}}>
   <form className="action-form" onSubmit={async e=>{
    e.preventDefault();setBusy(true);setError(null);const f=new FormData(e.currentTarget);
    try{const r=await client.send(base,{company:f.get('company'),contact:f.get('contact'),email:f.get('email'),phone:f.get('phone')||null,taxIdentifier:f.get('tax')||null,verificationReference:f.get('verification'),verified:f.get('verified')==='on'});refresh();setCreate(false);await issue(r.id)}
    catch(e){setError(e)}finally{setBusy(false)}
   }}>
    <label>Registered company name<input name="company" required maxLength={200}/></label>
    <div className="field-row"><label>Authorized representative<input name="contact" required maxLength={200}/></label><label>Representative work email<input name="email" type="email" required maxLength={254}/></label></div>
    <div className="field-row"><label>Contact phone (optional)<input name="phone" maxLength={200}/></label><label>Company tax identifier (optional)<input name="tax" maxLength={200}/></label></div>
    <label>Verification reference<textarea name="verification" required minLength={5} maxLength={1000} placeholder="Record the company document/reference checked and how you confirmed the representative’s authority."/></label>
    <label className="verification-check"><input name="verified" type="checkbox" required/>I checked the company’s identity and independently confirmed this representative is authorized to manage its reservations and billing.</label>
    <p className="helper">This is a recorded staff review. Aurevia does not automatically validate company documents or email ownership. Send the activation code only through the verified contact channel.</p>
    <ErrorBox error={error}/><div className="form-footer"><Button secondary type="button" disabled={busy} onClick={()=>setCreate(false)}>Go back</Button><Button type="submit" busy={busy}>Approve & create invitation</Button></div>
   </form>
  </Modal>}
  {invitation&&<Modal title="Your company invitation is ready" subtitle="Share this once with the verified representative." onClose={()=>setInvitation(null)}>
   <div className="action-form"><p>Approved work email: <strong>{invitation.email}</strong></p><p>Activation page: <Link to="/account/activate">{window.location.origin}/account/activate</Link></p>
    <label>Single-use activation code<input className="invitation-code" readOnly value={invitation.activationCode} onFocus={e=>e.target.select()}/></label>
    <Button secondary onClick={async()=>{try{await navigator.clipboard.writeText(invitation.activationCode);setCopied(true)}catch{setCopied(false)}}}><Copy size={15}/>{copied?'Code copied':'Copy activation code'}</Button>
    <p>Expires {new Date(invitation.expiresAt).toLocaleString()}.</p><div className="notice">No email has been sent. Share the code through your verified contact channel. It is shown only now; replacing an invitation invalidates the previous code.</div>
    <div className="form-footer"><Button onClick={()=>setInvitation(null)}>Done</Button></div>
   </div>
  </Modal>}
  {selected&&<Modal title={selected.status==='suspended'?'Resume company access?':'Suspend company access?'} subtitle={selected.company_name} onClose={()=>{if(!busy)setSelected(null)}}>
   <form className="action-form" onSubmit={async e=>{e.preventDefault();const f=new FormData(e.currentTarget);setBusy(true);setError(null);try{await client.send(`${base}/${selected.id}/access`,{enabled:selected.status==='suspended',reason:f.get('reason')});setSelected(null);refresh()}catch(e){setError(e)}finally{setBusy(false)}}}>
    <p>{selected.status==='suspended'?'The representative can sign in again after access resumes. An unactivated account needs a fresh invitation.':'This revokes active sessions and outstanding invitations. Existing reservations and bills remain recorded for staff to manage.'}</p>
    <label>Reason<textarea name="reason" required maxLength={1000}/></label><ErrorBox error={error}/><div className="form-footer"><Button secondary type="button" disabled={busy} onClick={()=>setSelected(null)}>Go back</Button><Button type="submit" busy={busy}>Confirm access change</Button></div>
   </form>
  </Modal>}
  {history&&<Modal title="Corporate access activity" subtitle={history.company_name} onClose={()=>setHistory(null)}><div className="action-form"><p>Verification: {history.verification_reference}</p><Table rows={history.history} columns={[{key:'action',label:'Action',render:r=><Badge value={r.action}/>},{key:'at',label:'When',render:r=>new Date(r.at).toLocaleString()},{key:'note',label:'Reference / reason'}]}/><p className="helper">Most recent 20 events. The complete history remains in the database.</p></div></Modal>}
 </>;
}

export function CorporateActivation({onLogin}:{onLogin:(user:Row)=>void}){
 const [busy,setBusy]=useState(false),[error,setError]=useState<unknown>(null);
 const navigate=useNavigate();
 return <div className="login-page"><div className="login-visual"><Link to="/"><Brand/></Link><div><p className="eyebrow">AUREVIA FOR BUSINESS</p><h1>A trusted partnership.<br/><em>A personal welcome.</em></h1><p>Considered stays for the people behind your business.</p></div><span>AUREVIA HOTELS & RESORTS</span></div>
  <main className="login-panel"><Link className="back-link" to="/account/login">← Back to guest sign in</Link><div className="login-card"><div className="login-symbol"><Building2 size={23}/></div><p className="eyebrow">BY INVITATION</p><h1>Welcome to your company account.</h1><p>Use the code from your Aurevia property contact and the work email they verified. You’ll use the regular guest sign-in page after activation.</p>
   <form onSubmit={async e=>{e.preventDefault();setBusy(true);setError(null);const f=new FormData(e.currentTarget);if(f.get('password')!==f.get('confirm')){setError(new Error('Your passwords do not match.'));setBusy(false);return}try{const r=await api('/portal/corporate/activate',{method:'POST',body:JSON.stringify({email:f.get('email'),code:String(f.get('code')).trim(),password:f.get('password')})});setGuestToken(r.token);onLogin(r.user);navigate('/account/stays')}catch(e){setError(e)}finally{setBusy(false)}}}>
    <label>Verified work email<input name="email" type="email" required autoComplete="email" maxLength={254}/></label>
    <label>Activation code<input name="code" required autoComplete="off" spellCheck={false} maxLength={100} placeholder="Paste your single-use invitation code"/></label>
    <label>Create password<input name="password" type="password" required autoComplete="new-password" minLength={12} maxLength={128}/></label>
    <label>Confirm password<input name="confirm" type="password" required autoComplete="new-password" minLength={12} maxLength={128}/></label>
    <ErrorBox error={error}/><Button type="submit" busy={busy}>Activate company account <ArrowRight size={16}/></Button>
   </form><p className="helper">Codes expire after 48 hours. If yours is expired or already used, contact your property. If you already activated your account, sign in normally.</p>
  </div><small>Corporate access · Approved by your Aurevia property</small></main>
 </div>;
}
