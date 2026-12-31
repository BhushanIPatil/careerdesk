import React from 'react';
import {createRoot} from 'react-dom/client';
import Auth from './Auth';
import ToastViewport from './components/ToastViewport';
import './style.css';
import './ui-polish.css';
createRoot(document.getElementById('root')).render(<React.StrictMode><Auth/><ToastViewport/></React.StrictMode>);
