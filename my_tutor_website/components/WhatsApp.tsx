'use client';

import Link from 'next/link';
import { useEffect, useState } from 'react';
import { fetchSupportWhatsApp } from '@/lib/backend';
import Icon from './Icon';

/** Build 107 (8): the real support number from Admin → Settings; nothing is shown until one is set there. */
export function useSupportWhatsApp() {
  const [wa, setWa] = useState<{ link: string; shown: string } | null>(null);
  useEffect(() => {
    let on = true;
    fetchSupportWhatsApp().then((x) => on && setWa(x));
    return () => {
      on = false;
    };
  }, []);
  return wa;
}

export function WhatsAppFooterLink() {
  const wa = useSupportWhatsApp();
  return wa ? <a href={wa.link}>WhatsApp</a> : null;
}

export function WhatsAppContactCard({ label }: { label: string }) {
  const wa = useSupportWhatsApp();
  if (!wa) return null;
  return (
    <a className="card contact-row" href={wa.link}>
      <span className="contact-icon wa"><Icon name="chat" /></span>
      <span><b>{label}</b><small dir="ltr">{wa.shown}</small></span>
    </a>
  );
}

/** "No tutor found" button: WhatsApp when a number is set, otherwise the contact page. */
export function WhatsAppOrContact({ lang, label }: { lang: string; label: string }) {
  const wa = useSupportWhatsApp();
  return wa ? (
    <a className="btn btn-primary" href={wa.link}>{label}</a>
  ) : (
    <Link className="btn btn-primary" href={`/${lang}/contact/`}>{label}</Link>
  );
}
