import React from 'react';
import {createRoot} from 'react-dom/client';
import Auth from './Auth';
import './style.css';
import './ui-polish.css';
createRoot(document.getElementById('root')).render(<React.StrictMode><Auth/></React.StrictMode>);
