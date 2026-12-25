import type { Lang } from './i18n';

export type T = { ar: string; en: string };
export const t = (v: T, l: Lang) => v[l];

export type IconName =
  | 'calc' | 'globe' | 'book' | 'atom' | 'flask' | 'dna' | 'award' | 'code' | 'quran' | 'chart' | 'chat' | 'kid';

export type Subject = { id: string; name: T; icon: IconName; color: string };

export const subjects: Subject[] = [
  { id: 'math', name: { ar: 'الرياضيات', en: 'Math' }, icon: 'calc', color: '#2F6BFF' },
  { id: 'english', name: { ar: 'اللغة الإنجليزية', en: 'English' }, icon: 'globe', color: '#7B61FF' },
  { id: 'arabic', name: { ar: 'اللغة العربية', en: 'Arabic' }, icon: 'book', color: '#0E8F7E' },
  { id: 'physics', name: { ar: 'الفيزياء', en: 'Physics' }, icon: 'atom', color: '#F59E0B' },
  { id: 'chemistry', name: { ar: 'الكيمياء', en: 'Chemistry' }, icon: 'flask', color: '#22B573' },
  { id: 'biology', name: { ar: 'الأحياء', en: 'Biology' }, icon: 'dna', color: '#E5484D' },
  { id: 'exams', name: { ar: 'اختبارات دولية', en: 'Test prep' }, icon: 'award', color: '#FF7A45' },
  { id: 'programming', name: { ar: 'البرمجة', en: 'Programming' }, icon: 'code', color: '#12203A' },
  { id: 'quran', name: { ar: 'القرآن والتجويد', en: 'Quran & Tajweed' }, icon: 'quran', color: '#0A6E61' },
  { id: 'accounting', name: { ar: 'المحاسبة والمالية', en: 'Accounting' }, icon: 'chart', color: '#5B45D6' },
  { id: 'french', name: { ar: 'اللغة الفرنسية', en: 'French' }, icon: 'chat', color: '#0EA5E9' },
  { id: 'kids', name: { ar: 'تأسيس الأطفال', en: 'Kids foundation' }, icon: 'kid', color: '#EC4899' },
];

export const subjectById = (id: string) => subjects.find((s) => s.id === id) ?? subjects[0];

export const levels: { id: string; name: T; factor: number }[] = [
  { id: 'elementary', name: { ar: 'ابتدائي', en: 'Elementary' }, factor: 0.85 },
  { id: 'middle', name: { ar: 'إعدادي', en: 'Middle school' }, factor: 0.9 },
  { id: 'high', name: { ar: 'ثانوي', en: 'High school' }, factor: 1 },
  { id: 'university', name: { ar: 'جامعي', en: 'University' }, factor: 1.2 },
  { id: 'adult', name: { ar: 'مهنيون', en: 'Professionals' }, factor: 1.3 },
];

export const popular: T[] = [
  { ar: 'IELTS', en: 'IELTS' },
  { ar: 'رياضيات ثانوي', en: 'High-school math' },
  { ar: 'فيزياء', en: 'Physics' },
  { ar: 'SAT', en: 'SAT' },
  { ar: 'بايثون', en: 'Python' },
];

export type Review = { by: T; stars: number; text: T; date: string };

export type Tutor = {
  id: string;
  /** true = loaded from the backend (approved in the admin dashboard) */
  live?: boolean;
  name: T;
  headline: T;
  about: T;
  subjects: string[];
  tags: T[];
  rating: number;
  reviews: number;
  hours: number;
  students: number;
  price: number;
  maxDiscount: number;
  /** Round F: Syrian pounds per dollar from the admin settings (0 / absent = show dollars). */
  sypRate?: number;
  available: boolean;
  instant: boolean;
  isNew: boolean;
  gender: 'm' | 'f';
  country: T;
  languages: T[];
  years: number;
  match: number;
  color: string;
  inPerson: boolean;
  cancelHours: number;
  reviewList: Review[];
};

export const initialOf = (name: string) => name.replace(/^(م\.|أ\.|د\.|الشيخ|Dr\.|Sheikh)\s*/, '').charAt(0);

export const discountFor = (tutor: Tutor, hours: number) => {
  if (!tutor.maxDiscount || hours < 4) return 0;
  const f = hours >= 20 ? 1 : hours >= 12 ? 0.75 : hours >= 8 ? 0.5 : 0.25;
  return Math.max(1, Math.round(tutor.maxDiscount * f));
};

export const BASE = process.env.NEXT_PUBLIC_BASE_PATH || '';
export const APP_URL = process.env.NEXT_PUBLIC_APP_URL || 'https://app.dars.app';
/**
 * Build 107 (8): the support WhatsApp number comes from Admin → Settings (support_whatsapp). A missing number or the
 * old placeholder (+963 000 000 000) gives null, and the site then shows no WhatsApp link at all.
 */
export function whatsAppLink(v: unknown): { link: string; shown: string } | null {
  const raw = typeof v === 'string' ? v : v == null ? '' : String(v);
  const digits = raw.replace(/\D/g, '').replace(/^00/, '');
  if (digits.length < 8 || digits.length > 15) return null;
  if (/^0+$/.test(digits.slice(3)) || /^0+$/.test(digits)) return null; // placeholder
  return { link: `https://wa.me/${digits}`, shown: `+${digits}` };
}

/** Round F: a dollar price as shown on the site — Syrian pounds with the dollars small, or dollars when no rate. */
export function fmtPrice(usd: number, rate: number | undefined, lang: 'ar' | 'en'): string {
  if (!rate || rate <= 0) return `$${usd}`;
  const syp = Math.round(usd * rate).toLocaleString('en-US');
  return `${syp} ${lang === 'ar' ? 'ل.س' : 'SYP'} ($${usd})`;
}
