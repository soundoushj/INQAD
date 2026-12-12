import { useState } from 'react'
import { Icon } from './ui'

export const isEmail = v => /^[^\s@]+@[^\s@]+\.[^\s@]+$/.test(v.trim())

export function Field({ id, label, error, wrap = '', type = 'text', ...props }) {
  const [show, setShow] = useState(false)
  const password = type === 'password'
  return <div className={`acc-field ${wrap}`}>
    <label htmlFor={id}>{label}</label>
    <div>
      <input id={id} name={id} type={password && show ? 'text' : type} aria-invalid={!!error} aria-describedby={error ? `${id}-error` : undefined} {...props} />
      {password && <button type="button" aria-label={show ? 'Hide password' : 'Show password'} aria-pressed={show} onClick={() => setShow(!show)}><Icon n={show ? 'visibility_off' : 'visibility'} /></button>}
    </div>
    {error && <p id={`${id}-error`} role="alert">{error}</p>}
  </div>
}

export const Select = ({ id, label, error, wrap = '', options, placeholder, ...props }) => <div className={`acc-field ${wrap}`}>
  <label htmlFor={id}>{label}</label>
  <div className="sel">
    <select id={id} name={id} aria-invalid={!!error} aria-describedby={error ? `${id}-error` : undefined} {...props}>
      {placeholder && <option value="">{placeholder}</option>}
      {options.map(o => <option key={o}>{o}</option>)}
    </select>
    <Icon n="expand_more" />
  </div>
  {error && <p id={`${id}-error`} role="alert">{error}</p>}
</div>

export const Area = ({ id, label, error, wrap = '', ...props }) => <div className={`acc-field ${wrap}`}>
  <label htmlFor={id}>{label}</label>
  <div><textarea id={id} name={id} aria-invalid={!!error} {...props} /></div>
  {error && <p id={`${id}-error`} role="alert">{error}</p>}
</div>

export const Status = ({ status }) => status.text ? <p className={`acc-status ${status.type}`} role={status.type === 'error' ? 'alert' : 'status'}>{status.text}</p> : null
