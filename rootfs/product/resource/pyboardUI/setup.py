from distutils.core import setup
from Cython.Build import cythonize

setup(name='pyboardgui',
     ext_modules=cythonize('pyboardgui.py'))
