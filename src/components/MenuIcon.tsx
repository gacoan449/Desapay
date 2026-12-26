import React from 'react';
import {
  Bolt,
  Bus,
  Car,
  Contact,
  Flame,
  Gamepad2,
  Gauge,
  HeartPulse,
  Landmark,
  LayoutGrid,
  Phone,
  PlayCircle,
  QrCode,
  ReceiptText,
  RefreshCw,
  Router,
  ShoppingBag,
  ShoppingCart,
  Smartphone,
  Tv,
  Wallet,
  Droplets,
  Wifi,
  Cpu,
} from 'lucide-react';

interface MenuIconProps {
  iconKey: string;
  className?: string;
  color?: string;
}

export const MenuIcon: React.FC<MenuIconProps> = ({ iconKey, className = 'w-5 h-5', color }) => {
  const style = color ? { color } : undefined;
  switch (iconKey) {
    case 'shopping_cart':
      return <ShoppingCart className={className} style={style} />;
    case 'phone_android':
      return <Smartphone className={className} style={style} />;
    case 'wifi':
      return <Wifi className={className} style={style} />;
    case 'phone':
      return <Phone className={className} style={style} />;
    case 'bolt':
      return <Bolt className={className} style={style} />;
    case 'sports_esports':
    case 'gamepad':
      return <Gamepad2 className={className} style={style} />;
    case 'wallet':
      return <Wallet className={className} style={style} />;
    case 'shopping_bag':
      return <ShoppingBag className={className} style={style} />;
    case 'play':
      return <PlayCircle className={className} style={style} />;
    case 'update':
      return <RefreshCw className={className} style={style} />;
    case 'qr':
      return <QrCode className={className} style={style} />;
    case 'sim':
      return <Cpu className={className} style={style} />;
    case 'meter':
      return <Gauge className={className} style={style} />;
    case 'router':
      return <Router className={className} style={style} />;
    case 'water':
      return <Droplets className={className} style={style} />;
    case 'health':
      return <HeartPulse className={className} style={style} />;
    case 'receipt':
      return <ReceiptText className={className} style={style} />;
    case 'contact_phone':
      return <Contact className={className} style={style} />;
    case 'tv':
      return <Tv className={className} style={style} />;
    case 'account_balance':
      return <Landmark className={className} style={style} />;
    case 'fire':
      return <Flame className={className} style={style} />;
    case 'car':
      return <Car className={className} style={style} />;
    case 'bus':
      return <Bus className={className} style={style} />;
    default:
      return <LayoutGrid className={className} style={style} />;
  }
};
